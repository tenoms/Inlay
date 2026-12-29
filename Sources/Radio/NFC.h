// Apple's NFC driver as nfcd uses it. Nothing here is public: it was read from the libraries of iOS 16.3.1, see docs/driver.md.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct NFDriver *NFDriverRef;
/// A tag in the field, or the reader the phone is held to.
typedef struct NFRemote *NFRemoteRef;
/// 0 is good, 6 lost, 12 no NDEF.
typedef uint32_t NFStatus;
typedef struct { const uint8_t *bytes; size_t length; } NFData;

/// kind: 1 type A, 2 type B, 3 FeliCa, 4 MIFARE, 5 ISO 15693, 6 Topaz, 7 Barcode.
typedef struct {
    NFRemoteRef handle;
    uint32_t kind;
    union {
        struct { uint32_t subtype; uint8_t sak, atqa[2], history[48], historyLength, sfgi; } a;
        struct { uint8_t idmLength, idm[10], pmm[8], system[2]; } felica;
        struct { uint8_t uid[8], uidLength, dsfid, flags, afi; } iso15693;
        uint8_t raw[60];
    };
    uint8_t uid[16], uidLength;
} NFTag;
typedef struct { bool readable, writable; uint64_t used, capacity; } NFNdefInfo;
/// Zero is Apple's default for everything, such as 300 ms from one look for tags to the next. Without the options it really is zero.
typedef struct { const char *path, *auxiliaryPath; const void *queue; uint32_t flags, period, timeout, reserved[3]; } NFOptions;
/// Polling and emulation exclude each other.
typedef struct { bool detectsField; uint32_t polling; bool express; uint32_t emulation; bool secureElementReads; } NFMode;
/// Who answers a reader. In `host`, 2 is this process while it emulates and 3 while it reads.
typedef struct { uint32_t secureElement, host; struct { uint8_t length, aid[16]; } applications[10]; uint64_t applicationCount; uint8_t reserved; bool everythingToHost; } NFRouting;
/// The tag a reader finds, before any command. timing is TB(1) of the answer to select: the upper half says how long the reader waits for an answer,
/// 0.3 ms times two to the power of it, and the lower half how long it waits before the first command.
typedef struct { uint32_t host, technology; bool enabled; uint8_t uid[10], uidLength, history[48], historyLength, sak, atqa[2], maxRate, timing; } NFListenConfig;

_Static_assert(sizeof(NFTag) == 96 && offsetof(NFTag, a.sak) == 16 && offsetof(NFTag, felica.pmm) == 23 && offsetof(NFTag, iso15693.dsfid) == 21 && offsetof(NFTag, uid) == 72, "NFTag");
_Static_assert(sizeof(NFNdefInfo) == 24 && sizeof(NFMode) == 20 && offsetof(NFMode, emulation) == 12, "NFNdefInfo, NFMode");
_Static_assert(sizeof(NFRouting) == 200 && offsetof(NFRouting, everythingToHost) == 193, "NFRouting");
_Static_assert(sizeof(NFListenConfig) == 76 && offsetof(NFListenConfig, sak) == 69 && offsetof(NFListenConfig, timing) == 73, "NFListenConfig");
_Static_assert(sizeof(NFOptions) == 48 && offsetof(NFOptions, flags) == 24, "NFOptions");

NFDriverRef NFDriverOpen(const NFOptions *, bool *supported);
/// Without it, Apple's code quits the process when the chip hangs.
void NFDriverPreventReset(NFDriverRef, bool);
NFStatus NFDriverLoadStack(NFDriverRef, uint32_t flags);
/// event: 1 the field of a reader (context, whether it is there), 6 a reader (context, remote), 11 tags (context, list, count, whether there are too many). A card that speaks several protocols is in the list once for each.
void NFDriverSetCallback(NFDriverRef, uint32_t event, const void *function, void *context);
void NFDriverSetExpressConfig(NFDriverRef, uint8_t);
void NFDriverConfigureReaderModeRFForTransitPartner(NFDriverRef, uint32_t, uint32_t);
bool NFDriverConfigureVASPolling(NFDriverRef, const void *, int);
bool NFDriverChangeReaderModeDynamicRFSetting(NFDriverRef, const int32_t *, uint32_t count);
void NFDriverSetPollingConfig(NFDriverRef, uint32_t technologies, uint32_t rates);
bool NFDriverSetConfiguration(NFDriverRef, const NFMode *, const NFRouting *);
bool NFDriverRestartDiscovery(NFDriverRef, bool stopFirst);
NFStatus NFDriverRemoteDevConnect(NFDriverRef, NFRemoteRef);
NFStatus NFDriverRemoteDevDisconnect(NFDriverRef, NFRemoteRef, uint32_t);
NFStatus NFDriverRemoteDevCheckPresence(NFDriverRef, NFRemoteRef);
NFStatus NFDriverRemoteDevCheckNdef(NFDriverRef, NFRemoteRef, NFNdefInfo *);
NFStatus NFDriverRemoteDevReadNdef(NFDriverRef, NFRemoteRef, NFData *buffer, uint32_t *length);
NFStatus NFDriverRemoteDevWriteNdef(NFDriverRef, NFRemoteRef, const NFData *);
NFStatus NFDriverRemoteDevWriteLockNdef(NFDriverRef, NFRemoteRef);
/// Says it went well even when it did not.
NFStatus NFDriverRemoteDevFormatNdef(NFDriverRef, NFRemoteRef, const NFData *key);
NFStatus NFDriverRemoteDeviceIso14443Transceive(NFDriverRef, NFRemoteRef, const NFData *, NFData **answer, double timeout);
/// The data belongs to the block.
void NFDriverRemoteDevReceiveAsync(NFDriverRef, NFRemoteRef, void (^)(NFStatus, NFData *));
bool NFDriverRemoteDevSend(NFDriverRef, NFRemoteRef, const uint8_t *, uint32_t);
NFData *NFDataCreateWithBytes(const void *, size_t);
NFData *NFDataCreateWithLength(size_t);
void NFDataRelease(NFData *);
/// kind 0 is the driver's own log. The function gets a level, the text as for printf, and what belongs into it.
void NFLogSetLogger(uint32_t kind, const void *function);
/// Answers 13 when it has begun, and 49 when there is no such hardware.
uint64_t phLibNfc_Mgt_SetCE_ConfigParams(uint64_t hardware, const NFListenConfig *, void (*done)(uint64_t, void *, uint32_t), void *context);
