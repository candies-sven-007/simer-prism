#ifndef SIMER_MSVC_COMPAT_UNISTD_H
#define SIMER_MSVC_COMPAT_UNISTD_H

#ifdef _MSC_VER
#include <BaseTsd.h>
#include <io.h>
#include <process.h>
#include <string.h>

#ifndef _SSIZE_T_DEFINED
#define _SSIZE_T_DEFINED
typedef SSIZE_T ssize_t;
#endif

#ifndef strcasecmp
#define strcasecmp _stricmp
#endif
#ifndef strncasecmp
#define strncasecmp _strnicmp
#endif

#ifndef __attribute__
#define __attribute__(x)
#endif

/* Ensure C99 bare `inline` definitions in third_party/*.c emit external symbols */
#ifndef inline
#define inline
#endif
#endif /* _MSC_VER */

#endif /* SIMER_MSVC_COMPAT_UNISTD_H */
