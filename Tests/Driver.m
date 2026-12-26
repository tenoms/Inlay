#import "Driver.h"
#import <notify.h>

typedef void (^Receiver)(NFStatus, NFData *);
@implementation Rehearsal {
@public
    void (*onTags)(void *, const NFTag *, uint32_t, uint32_t);
    void (*onReader)(void *, NFRemoteRef);
    void (*onField)(void *, bool);
    NFMode now;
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
        one.uid = [NSData dataWithBytes:(uint8_t[]){4, 0x6F, 0x21, 0x9A, 0x5C, 0x12, 0x80} length:7];
        one.version = [NSData dataWithBytes:(uint8_t[]){0, 4, 4, 2, 1, 0, 0x0F, 3} length:8];
        one.memory = [NSMutableData dataWithLength:180];
        (one.capacity = 137), (one.isFormatted = YES);
        static int token;
        notify_register_dispatch("inlay.tag", &token, dispatch_get_main_queue(), ^(int t) { [one findTag]; });
        notify_register_dispatch("inlay.pass", &token, dispatch_get_main_queue(), ^(int t) { [one pass]; });
        notify_register_dispatch("inlay.reader", &token, dispatch_get_main_queue(), ^(int t) { [one readAll]; });
    });
    return one;
}
- (NFMode)mode { return now; }
- (void)findTag {
    NFTag tag = {.handle = (NFRemoteRef)1, .kind = 1, .uidLength = self.uid.length};
    tag.a.sak = self.sak;
    tag.a.atqa[0] = 0x44;
    memcpy(tag.uid, self.uid.bytes, self.uid.length);
    self.isGone = NO;
    if (now.polling) onTags(NULL, &tag, 1, 0);
}
- (void)pass { onField(NULL, true); }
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
    commands = list.mutableCopy, answers = [NSMutableArray new], done = then;
    onField(NULL, true);
    onReader(NULL, (NFRemoteRef)2);
}
/// The next command, or the end of the field.
- (void)next {
    if (!receiver) return;
    Receiver current = receiver;
    receiver = nil;
    if (commands.count) {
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
#define LOSE if (R.isGone) return 6

NFDriverRef NFDriverOpen(const void *o, bool *s) { return (NFDriverRef)1; }
void NFDriverPreventReset(NFDriverRef d, bool p) {}
NFStatus NFDriverLoadStack(NFDriverRef d, uint32_t f) { return 0; }
void NFDriverSetCallback(NFDriverRef d, uint32_t event, const void *function, void *c) { if (event == 11) R->onTags = function; else if (event == 1) R->onField = function; else R->onReader = function; }
void NFDriverSetExpressConfig(NFDriverRef d, uint8_t e) {}
void NFDriverConfigureReaderModeRFForTransitPartner(NFDriverRef d, uint32_t a, uint32_t b) {}
bool NFDriverConfigureVASPolling(NFDriverRef d, const void *c, int n) { return true; }
bool NFDriverChangeReaderModeDynamicRFSetting(NFDriverRef d, const int32_t *l, uint32_t n) { return true; }
void NFDriverSetPollingConfig(NFDriverRef d, uint32_t t, uint32_t r) {}
bool NFDriverSetConfiguration(NFDriverRef d, const NFMode *mode, const NFRouting *routing) { R->now = *mode; return !(mode->polling && mode->emulation); }
bool NFDriverRestartDiscovery(NFDriverRef d, bool s) { return true; }
NFStatus NFDriverRemoteDevConnect(NFDriverRef d, NFRemoteRef t) { LOSE; return 0; }
NFStatus NFDriverRemoteDevDisconnect(NFDriverRef d, NFRemoteRef t, uint32_t m) { return 0; }
NFStatus NFDriverRemoteDevCheckPresence(NFDriverRef d, NFRemoteRef t) { return 6; }
NFStatus NFDriverRemoteDevCheckNdef(NFDriverRef d, NFRemoteRef t, NFNdefInfo *info) {
    LOSE;
    *info = (NFNdefInfo){true, !R.isLocked, R.message.length, R.capacity};
    return R.isFormatted ? 0 : 12;
}
NFStatus NFDriverRemoteDevReadNdef(NFDriverRef d, NFRemoteRef t, NFData *buffer, uint32_t *length) {
    LOSE;
    *length = (uint32_t)MIN(buffer->length, R.message.length);
    memcpy((void *)buffer->bytes, R.message.bytes, *length);
    return 0;
}
NFStatus NFDriverRemoteDevWriteNdef(NFDriverRef d, NFRemoteRef t, const NFData *data) { LOSE; if (!R.losesWrites) R.message = [NSData dataWithBytes:data->bytes length:data->length]; return 0; }
NFStatus NFDriverRemoteDevWriteLockNdef(NFDriverRef d, NFRemoteRef t) { LOSE; R.isLocked = YES; return 0; }
NFStatus NFDriverRemoteDevFormatNdef(NFDriverRef d, NFRemoteRef t, const NFData *key) { if (R.capacity) R.isFormatted = YES; return 0; }
NFStatus NFDriverRemoteDeviceIso14443Transceive(NFDriverRef d, NFRemoteRef t, const NFData *command, NFData **answer, double timeout) {
    LOSE;
    if (command->bytes[0] == 0x60 && R.version) *answer = NFDataCreateWithBytes(R.version.bytes, R.version.length);
    else if (command->bytes[0] == 0x30) *answer = NFDataCreateWithBytes(R.memory.bytes + command->bytes[1] * 4, 16);
    else return 7;
    return 0;
}
void NFDriverRemoteDevReceiveAsync(NFDriverRef d, NFRemoteRef r, void (^block)(NFStatus, NFData *)) { R->receiver = block; dispatch_async(dispatch_get_global_queue(0, 0), ^{ [R next]; }); }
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
void NFDataRelease(NFData *data) { free((void *)data->bytes); free(data); }
uint64_t phLibNfc_Mgt_SetCE_ConfigParams(uint64_t hardware, const NFListenConfig *look, void (*done)(uint64_t, void *, uint32_t), void *context) {
    if (hardware != 1) return 49;
    R.shownUID = [NSData dataWithBytes:look->uid length:look->uidLength];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ done(hardware, context, 0); });
    return 13;
}
