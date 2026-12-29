// A driver in place of Apple's, for the tests and the simulator: one tag and one reader that do as they are told.
#import <Foundation/Foundation.h>
#include "../Sources/Radio/NFC.h"

@interface Rehearsal : NSObject
@property (class, readonly, nonnull) Rehearsal *shared;
@property (nonatomic, nonnull) NSData *message;
@property (nonatomic) BOOL isFormatted, isLocked;
/// What the tag says before it is formatted, the key it takes, and how many protocols it speaks. The last one is that with the NDEF side.
@property (nonatomic) NFStatus blankStatus;
@property (nonatomic, nonnull) NSData *key;
@property (nonatomic) NSUInteger protocols;
/// Whether the tag or the reader stays where it is, and whether the tag takes its time.
@property (nonatomic) BOOL stays, isSlow;
/// How the phone looks to a reader now, and what the mode is.
@property (nonatomic, nullable) NSData *shownUID;
@property (nonatomic, readonly) NFMode mode;
/// Holds the phone to the tag.
- (void)findTag;
/// Holds the phone to a reader that only looks at the UID.
- (void)pass;
/// Brings the phone into the field of a reader that does not get to the card.
- (void)come;
/// Lets a reader read the message.
- (void)readAll;
/// Lets a reader send commands, and gives the answers.
- (void)talk:(nonnull NSArray<NSData *> *)commands then:(nonnull void (^)(NSArray<NSData *> *_Nonnull))done;
@end
