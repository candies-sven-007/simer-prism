package com.amandaus.simer.euicc;

public interface LpacBridge {
    int apduConnect();
    void apduDisconnect();
    int apduLogicChannelOpen(byte[] aid);
    void apduLogicChannelClose(int channel);
    byte[] apduTransmit(byte[] tx);
    int httpTransmit(String url, byte[] tx, String[] headers, byte[][] outRx);
}
