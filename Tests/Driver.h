// A driver in place of Apple's, for the tests and the simulator: one tag and one reader that do as they are told.
#import <Foundation/Foundation.h>
#include "../Sources/Radio/NFC.h"

@interface Rehearsal : NSObject
@property (class, readonly, nonnull) Rehearsal *shared;
@property (nonatomic, nonnull) NSData *message, *uid, *memory;
@property (nonatomic, nullable) NSData *version;
@property (nonatomic) uint8_t sak;
@property (nonatomic) NSUInteger capacity;
@property (nonatomic) BOOL isFormatted, isLocked, isGone, losesWrites;
/// How the phone looks to a reader now, and what the mode is.
@property (nonatomic, nullable) NSData *shownUID;
@property (nonatomic, readonly) NFMode mode;
/// Holds the phone to the tag.
- (void)findTag;
/// Holds the phone to a reader that only looks at the UID.
- (void)pass;
/// Lets a reader read the message.
- (void)readAll;
/// Lets a reader send commands, and gives the answers.
- (void)talk:(nonnull NSArray<NSData *> *)commands then:(nonnull void (^)(NSArray<NSData *> *_Nonnull))done;
@end
