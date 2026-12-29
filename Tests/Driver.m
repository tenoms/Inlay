#import "Driver.h"
#import <notify.h>

typedef void (^Receiver)(NFStatus, NFData *);
@implementation Rehearsal {
@public
    void (*onTags)(void *, const NFTag *, uint32_t, uint32_t);
    void (*onReader)(void *, NFRemoteRef);
    void (*onField)(void *, bool);
    void (*onLog)(int, const char *, ...);
    NFMode now;
    uint8_t patience;    // as a reader is told in the answer to select
    NFRemoteRef held;
    bool isAsleep;
    Receiver receiver;
    NSMutableArray<NSData *> *commands, *answers;
    void (^done)(NSArray<NSData *> *);
}
+ (Rehearsal *)shared {
    static Rehearsal *one;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        one = [Rehearsal new];
        one.message = [NSData data];
        one.isFormatted = YES;
        one.blankStatus = 12;
        one.key = [NSData dataWithBytes:(uint8_t[]){0x00, 0xA1, 0xB2, 0xC3, 0xD4, 0xE5} length:6];
        one.protocols = 1;
        static int token;
        notify_register_dispatch("inlay.tag", &token, dispatch_get_main_queue(), ^(int t) { [one findTag]; });
        notify_register_dispatch("inlay.pass", &token, dispatch_get_main_queue(), ^(int t) { [one pass]; });
        notify_register_dispatch("inlay.reader", &token, dispatch_get_main_queue(), ^(int t) { [one readAll]; });
    });
    return one;
}
- (NFMode)mode { return now; }
- (void)findTag {
    NFTag tags[4];
    for (NSUInteger i = 0; i < self.protocols; i++) tags[i] = (NFTag){.handle = (NFRemoteRef)(10 + i), .kind = 1, .a = {.atqa = {0x44}}, .uid = {4, 0x6F, 0x21, 0x9A, 0x5C, 0x12, 0x80}, .uidLength = 7};
    isAsleep = false;
    if (now.polling) onTags(NULL, tags, (uint32_t)self.protocols, 0);
}
/// Set up for express cards, the chip only looks for a field, and no reader finds it.
- (BOOL)isCard { return now.emulation && !now.express; }
- (void)come { if (self.isCard) onField(NULL, true); }
- (void)pass {
    if (!self.isCard) return;
    onField(NULL, true);
    onLog(5, "%s:%i target lost", "_Callback_NFDriverNotifyDiscovery", 2285);
}
/// What a phone does that is held to a tag.
- (void)readAll {
    NSMutableArray *list = [NSMutableArray new];
    for (NSString *hex in @[@"00A4040007D276000085010100", @"00A4000C02E103", @"00B000000F", @"00A4000C02E104", @"00B0000002", @"00B0000200"]) {
        NSMutableData *command = [NSMutableData new];
        for (NSUInteger i = 0; i < hex.length; i += 2) {
            uint8_t byte = strtoul([hex substringWithRange:NSMakeRange(i, 2)].UTF8String, NULL, 16);
            [command appendBytes:&byte length:1];
        }
        [list addObject:command];
    }
    [self talk:list then:^(NSArray *answers) {}];
}
- (void)talk:(NSArray<NSData *> *)list then:(void (^)(NSArray<NSData *> *))then {
    if (!self.isCard) return then(@[]);
    commands = list.mutableCopy, answers = [NSMutableArray new], done = then;
    onField(NULL, true);
    onReader(NULL, (NFRemoteRef)2);
}
- (Receiver)take { @synchronized(self) { Receiver current = receiver; receiver = nil; return current; } }
/// The next command, or the end of the field.
- (void)next {
    if (self.stays && !commands.count) return;
    Receiver current = [self take];
    if (!current) return;
    if (commands.count && patience >= 7) {    // the way from the chip to the app and back takes some 20 ms
        NSData *command = commands.firstObject;
        [commands removeObjectAtIndex:0];
        current(0, NFDataCreateWithBytes(command.bytes, command.length));
    } else {
        current(18, NULL);
        if (done) done(answers);
    }
}
@end
#define R Rehearsal.shared

// Nothing is good with a tag that is not held, or that fell asleep after a command it did not take.
static NFStatus reach(NFRemoteRef tag) { return R->held == tag && !R->isAsleep ? 0 : 6; }
static bool hasNdef(NFRemoteRef tag) { return (NSUInteger)tag == 9 + R.protocols; }

NFDriverRef NFDriverOpen(const NFOptions *o, bool *s) { return o ? (NFDriverRef)1 : NULL; }
void NFDriverPreventReset(NFDriverRef d, bool p) {}
NFStatus NFDriverLoadStack(NFDriverRef d, uint32_t f) { return 0; }
void NFDriverSetCallback(NFDriverRef d, uint32_t event, const void *function, void *c) { if (event == 11) R->onTags = function; else if (event == 1) R->onField = function; else R->onReader = function; }
void NFDriverSetExpressConfig(NFDriverRef d, uint8_t e) {}
void NFDriverConfigureReaderModeRFForTransitPartner(NFDriverRef d, uint32_t a, uint32_t b) {}
bool NFDriverConfigureVASPolling(NFDriverRef d, const void *c, int n) { return true; }
bool NFDriverChangeReaderModeDynamicRFSetting(NFDriverRef d, const int32_t *l, uint32_t n) { return true; }
void NFDriverSetPollingConfig(NFDriverRef d, uint32_t t, uint32_t r) {}
bool NFDriverSetConfiguration(NFDriverRef d, const NFMode *mode, const NFRouting *routing) {
    R->now = *mode; R->held = NULL;
    Receiver current = [R take];
    if (current) current(56, NULL);    // nothing more will come
    return !(mode->polling && mode->emulation);
}
bool NFDriverRestartDiscovery(NFDriverRef d, bool s) { return true; }
NFStatus NFDriverRemoteDevConnect(NFDriverRef d, NFRemoteRef t) { if (R->held) return 1; R->held = t; R->isAsleep = false; return 0; }
NFStatus NFDriverRemoteDevDisconnect(NFDriverRef d, NFRemoteRef t, uint32_t m) { if (R->held == t) R->held = NULL; return 0; }
NFStatus NFDriverRemoteDevCheckPresence(NFDriverRef d, NFRemoteRef t) { return R.stays ? reach(t) : 6; }
NFStatus NFDriverRemoteDevCheckNdef(NFDriverRef d, NFRemoteRef t, NFNdefInfo *info) {
    if (reach(t)) return reach(t);
    if (!hasNdef(t)) return 12;
    if (!R.isFormatted) return R.blankStatus;
    *info = (NFNdefInfo){true, !R.isLocked, R.message.length, 137};
    return 0;
}
NFStatus NFDriverRemoteDevReadNdef(NFDriverRef d, NFRemoteRef t, NFData *buffer, uint32_t *length) {
    if (R.isSlow) usleep(600000);
    *length = (uint32_t)MIN(buffer->length, R.message.length);
    memcpy((void *)buffer->bytes, R.message.bytes, *length);
    return 0;
}
NFStatus NFDriverRemoteDevWriteNdef(NFDriverRef d, NFRemoteRef t, const NFData *data) { if (reach(t)) return reach(t); R.message = [NSData dataWithBytes:data->bytes length:data->length]; return 0; }
NFStatus NFDriverRemoteDevWriteLockNdef(NFDriverRef d, NFRemoteRef t) { R.isLocked = YES; return 0; }
NFStatus NFDriverRemoteDevFormatNdef(NFDriverRef d, NFRemoteRef t, const NFData *key) {
    if (!reach(t) && hasNdef(t) && [R.key isEqual:[NSData dataWithBytes:key->bytes length:key->length]]) R.isFormatted = YES;
    R->isAsleep = true;
    return 0;    // whatever happened
}
NFStatus NFDriverRemoteDeviceIso14443Transceive(NFDriverRef d, NFRemoteRef t, const NFData *command, NFData **answer, double timeout) {
    static const uint8_t version[] = {0, 4, 4, 2, 1, 0, 0x0F, 3}, memory[180];  // of an NTAG213
    if (command->bytes[0] == 0x60) *answer = NFDataCreateWithBytes(version, sizeof version);
    else if (command->bytes[0] == 0x30) *answer = NFDataCreateWithBytes(memory + command->bytes[1] * 4, 16);
    else return 7;
    return 0;
}
void NFDriverRemoteDevReceiveAsync(NFDriverRef d, NFRemoteRef r, void (^block)(NFStatus, NFData *)) { @synchronized(R) { R->receiver = block; } dispatch_async(dispatch_get_global_queue(0, 0), ^{ [R next]; }); }
bool NFDriverRemoteDevSend(NFDriverRef d, NFRemoteRef r, const uint8_t *bytes, uint32_t length) { [R->answers addObject:[NSData dataWithBytes:bytes length:length]]; return true; }
NFData *NFDataCreateWithLength(size_t length) {
    NFData *data = malloc(sizeof *data);
    *data = (NFData){calloc(1, length + 1), length};
    return data;
}
NFData *NFDataCreateWithBytes(const void *bytes, size_t length) {
    NFData *data = NFDataCreateWithLength(length);
    memcpy((void *)data->bytes, bytes, length);
    return data;
}
void NFLogSetLogger(uint32_t kind, const void *function) { if (kind == 0) R->onLog = function; }
void NFDataRelease(NFData *data) { free((void *)data->bytes); free(data); }
uint64_t phLibNfc_Mgt_SetCE_ConfigParams(uint64_t hardware, const NFListenConfig *look, void (*done)(uint64_t, void *, uint32_t), void *context) {
    if (hardware != 1) return 49;
    R.shownUID = [NSData dataWithBytes:look->uid length:look->uidLength];
    R->patience = look->timing >> 4;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ done(hardware, context, 0); });
    return 13;
}
