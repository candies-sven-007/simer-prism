package com.amandaus.simer;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.media.AudioAttributes;
import android.media.AudioDeviceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.AudioTrack;
import android.media.MediaRecorder;
import android.media.ToneGenerator;
import android.media.audiofx.AcousticEchoCanceler;
import android.media.audiofx.NoiseSuppressor;
import android.util.Log;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Full-duplex PCM16 voice audio engine (AudioRecord + AudioTrack + circular ring buffer)
 * for Android Vo-WiFi RTP calls, supporting earpiece/speakerphone routing, mute, AEC, and DTMF.
 */
public final class SimerAudioBridge {
    private static final String TAG = "SimerAudioBridge";
    private static final int RING_CAPACITY_SAMPLES = 16000; // 2s at 8kHz / 1s at 16kHz

    private final Context mContext;
    private final AudioManager mAudioManager;

    private final Object mRingLock = new Object();
    private final short[] mMicRing = new short[RING_CAPACITY_SAMPLES];
    private int mRingRead = 0;
    private int mRingWrite = 0;
    private int mRingCount = 0;

    private volatile boolean mRunning = false;
    private volatile boolean mMuted = false;
    private AudioRecord mRecorder;
    private AudioTrack mPlayer;
    private AcousticEchoCanceler mAec;
    private NoiseSuppressor mNs;
    private Thread mCaptureThread;
    private ToneGenerator mToneGen;
    private int mSavedAudioMode = AudioManager.MODE_NORMAL;

    public SimerAudioBridge(Context context) {
        this.mContext = context.getApplicationContext();
        this.mAudioManager = (AudioManager) this.mContext.getSystemService(Context.AUDIO_SERVICE);
    }

    public Map<String, Object> listDevices() {
        List<Map<String, Object>> inputs = new ArrayList<>();
        List<Map<String, Object>> outputs = new ArrayList<>();
        if (mAudioManager != null) {
            AudioDeviceInfo[] inDevs = mAudioManager.getDevices(AudioManager.GET_DEVICES_INPUTS);
            for (AudioDeviceInfo d : inDevs) {
                Map<String, Object> m = new HashMap<>();
                m.put("id", d.getId());
                m.put("name", String.valueOf(d.getProductName()));
                m.put("type", d.getType());
                inputs.add(m);
            }
            AudioDeviceInfo[] outDevs = mAudioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
            for (AudioDeviceInfo d : outDevs) {
                Map<String, Object> m = new HashMap<>();
                m.put("id", d.getId());
                m.put("name", String.valueOf(d.getProductName()));
                m.put("type", d.getType());
                outputs.add(m);
            }
        }
        Map<String, Object> res = new HashMap<>();
        res.put("inputs", inputs);
        res.put("outputs", outputs);
        return res;
    }

    public synchronized boolean start(int sampleRate, int inDevId, int outDevId) {
        stop();
        int sr = (sampleRate == 8000 || sampleRate == 16000) ? sampleRate : 8000;

        if (mAudioManager != null) {
            mSavedAudioMode = mAudioManager.getMode();
            mAudioManager.setMode(AudioManager.MODE_IN_COMMUNICATION);
            mAudioManager.setSpeakerphoneOn(false);
        }

        // 1. Playback AudioTrack
        int minOut = AudioTrack.getMinBufferSize(
                sr, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT);
        int outBuf = Math.max(minOut * 2, (sr / 50) * 2 * 4);
        try {
            AudioAttributes attrs = new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build();
            AudioFormat fmt = new AudioFormat.Builder()
                    .setSampleRate(sr)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build();
            mPlayer = new AudioTrack.Builder()
                    .setAudioAttributes(attrs)
                    .setAudioFormat(fmt)
                    .setBufferSizeInBytes(outBuf)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build();
            mPlayer.play();
        } catch (Throwable t) {
            Log.e(TAG, "AudioTrack init failed", t);
            stop();
            return false;
        }

        // 2. Capture AudioRecord (guarded by RECORD_AUDIO permission)
        boolean hasMicPerm = mContext.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                == PackageManager.PERMISSION_GRANTED;
        if (hasMicPerm) {
            int minIn = AudioRecord.getMinBufferSize(
                    sr, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
            int inBuf = Math.max(minIn * 2, (sr / 50) * 2 * 4);
            try {
                mRecorder = new AudioRecord(
                        MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                        sr,
                        AudioFormat.CHANNEL_IN_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                        inBuf
                );
                if (mRecorder.getState() == AudioRecord.STATE_INITIALIZED) {
                    int sessionId = mRecorder.getAudioSessionId();
                    if (AcousticEchoCanceler.isAvailable()) {
                        try {
                            mAec = AcousticEchoCanceler.create(sessionId);
                            if (mAec != null) mAec.setEnabled(true);
                        } catch (Throwable ignored) {}
                    }
                    if (NoiseSuppressor.isAvailable()) {
                        try {
                            mNs = NoiseSuppressor.create(sessionId);
                            if (mNs != null) mNs.setEnabled(true);
                        } catch (Throwable ignored) {}
                    }
                    mRecorder.startRecording();
                } else {
                    mRecorder.release();
                    mRecorder = null;
                }
            } catch (Throwable t) {
                Log.w(TAG, "AudioRecord init failed", t);
                mRecorder = null;
            }
        } else {
            Log.w(TAG, "RECORD_AUDIO not granted; starting receive-only audio");
        }

        synchronized (mRingLock) {
            mRingRead = 0;
            mRingWrite = 0;
            mRingCount = 0;
        }

        mRunning = true;
        if (mRecorder != null) {
            final AudioRecord rec = mRecorder;
            final int frameSamples = Math.max(160, sr / 50);
            mCaptureThread = new Thread(() -> {
                short[] tmp = new short[frameSamples];
                while (mRunning) {
                    int got = rec.read(tmp, 0, tmp.length);
                    if (got <= 0) {
                        if (got < 0) break;
                        continue;
                    }
                    if (mMuted) {
                        for (int i = 0; i < got; i++) tmp[i] = 0;
                    }
                    synchronized (mRingLock) {
                        for (int i = 0; i < got; i++) {
                            mMicRing[mRingWrite] = tmp[i];
                            mRingWrite = (mRingWrite + 1) % RING_CAPACITY_SAMPLES;
                            if (mRingCount < RING_CAPACITY_SAMPLES) {
                                mRingCount++;
                            } else {
                                mRingRead = (mRingRead + 1) % RING_CAPACITY_SAMPLES;
                            }
                        }
                    }
                }
            }, "SimerAudioCapture");
            mCaptureThread.start();
        }
        return true;
    }

    public byte[] readPcmBytes(int maxSamples) {
        if (!mRunning || maxSamples <= 0) return new byte[0];
        short[] samples;
        int n;
        synchronized (mRingLock) {
            n = Math.min(maxSamples, mRingCount);
            if (n <= 0) return new byte[0];
            samples = new short[n];
            for (int i = 0; i < n; i++) {
                samples[i] = mMicRing[mRingRead];
                mRingRead = (mRingRead + 1) % RING_CAPACITY_SAMPLES;
            }
            mRingCount -= n;
        }
        byte[] out = new byte[n * 2];
        for (int i = 0; i < n; i++) {
            short v = samples[i];
            out[i * 2]     = (byte) (v & 0xFF);
            out[i * 2 + 1] = (byte) ((v >> 8) & 0xFF);
        }
        return out;
    }

    public int writePcmBytes(byte[] pcmBytes) {
        AudioTrack track = mPlayer;
        if (!mRunning || track == null || pcmBytes == null || pcmBytes.length < 2) return 0;
        int evenLen = pcmBytes.length & ~1;
        int written = track.write(pcmBytes, 0, evenLen, AudioTrack.WRITE_NON_BLOCKING);
        return written > 0 ? (written / 2) : 0;
    }

    public void setMute(boolean muted) {
        mMuted = muted;
    }

    public void setSpeakerphone(boolean enabled) {
        if (mAudioManager != null) {
            try {
                mAudioManager.setSpeakerphoneOn(enabled);
            } catch (Throwable ignored) {}
        }
    }

    public synchronized void playDtmf(String digit, int durationMs) {
        if (digit == null || digit.isEmpty()) return;
        int tone = mapDtmfTone(digit.charAt(0));
        if (tone < 0) return;
        try {
            if (mToneGen == null) {
                mToneGen = new ToneGenerator(AudioManager.STREAM_VOICE_CALL, 72);
            }
            mToneGen.startTone(tone, Math.max(60, Math.min(durationMs, 400)));
        } catch (Throwable t) {
            Log.w(TAG, "DTMF tone error", t);
        }
    }

    public synchronized void stop() {
        mRunning = false;
        if (mCaptureThread != null) {
            try { mCaptureThread.join(300); } catch (InterruptedException ignored) { Thread.currentThread().interrupt(); }
            mCaptureThread = null;
        }
        if (mAec != null) {
            try { mAec.release(); } catch (Throwable ignored) {}
            mAec = null;
        }
        if (mNs != null) {
            try { mNs.release(); } catch (Throwable ignored) {}
            mNs = null;
        }
        if (mRecorder != null) {
            try { mRecorder.stop(); } catch (Throwable ignored) {}
            try { mRecorder.release(); } catch (Throwable ignored) {}
            mRecorder = null;
        }
        if (mPlayer != null) {
            try { mPlayer.pause(); mPlayer.flush(); mPlayer.stop(); } catch (Throwable ignored) {}
            try { mPlayer.release(); } catch (Throwable ignored) {}
            mPlayer = null;
        }
        if (mToneGen != null) {
            try { mToneGen.release(); } catch (Throwable ignored) {}
            mToneGen = null;
        }
        if (mAudioManager != null) {
            try {
                mAudioManager.setSpeakerphoneOn(false);
                mAudioManager.setMode(mSavedAudioMode);
            } catch (Throwable ignored) {}
        }
    }

    private static int mapDtmfTone(char c) {
        switch (c) {
            case '0': return ToneGenerator.TONE_DTMF_0;
            case '1': return ToneGenerator.TONE_DTMF_1;
            case '2': return ToneGenerator.TONE_DTMF_2;
            case '3': return ToneGenerator.TONE_DTMF_3;
            case '4': return ToneGenerator.TONE_DTMF_4;
            case '5': return ToneGenerator.TONE_DTMF_5;
            case '6': return ToneGenerator.TONE_DTMF_6;
            case '7': return ToneGenerator.TONE_DTMF_7;
            case '8': return ToneGenerator.TONE_DTMF_8;
            case '9': return ToneGenerator.TONE_DTMF_9;
            case '*': return ToneGenerator.TONE_DTMF_S;
            case '#': return ToneGenerator.TONE_DTMF_P;
            default:  return -1;
        }
    }
}
