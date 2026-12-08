#import "OEGCSystemController.h"
#import "OEGCSystemResponder.h"
#import "OEGCSystemResponderClient.h"

@implementation OEGCSystemController

- (OEFileSupport)canHandleFile:(__kindof OEFile *)file
{
    NSString *ext = file.fileExtension.lowercaseString;

    // GCM and GCZ are GameCube exclusive disc formats
    if ([ext isEqualToString:@"gcm"] || [ext isEqualToString:@"gcz"])
        return OEFileSupportYes;

    // GameCube Magicword is 0xC2339F3D at disc offset 0x1C.
    // In uncompressed ISO: offset 0x1C.
    // In CISO: offset 0x801C.
    // In RVZ/WIA: the disc starts at 0x58 (WIAHeader2 is 0x58 bytes),
    // so disc offset 0x1C is at file offset 0x58 + 0x1C = 0x74.
    // (Note: Wii magic 0x5D1C9EA3 sits at disc offset 0x18 -> file 0x70).
    NSUInteger magicOffset = 0x1C;
    if ([ext isEqualToString:@"ciso"])
        magicOffset = 0x801C;
    else if ([ext isEqualToString:@"rvz"] || [ext isEqualToString:@"wia"])
        magicOffset = 0x74;

    NSData *dataBuffer = [file readDataInRange:NSMakeRange(magicOffset, 4)];
    NSData *comparisonData = [[NSData alloc] initWithBytes:(const uint8_t[]){ 0xC2, 0x33, 0x9F, 0x3D } length:4];

    if ([dataBuffer isEqualToData:comparisonData])
        return OEFileSupportYes;

    return OEFileSupportNo;
}

- (NSString *)serialLookupForFile:(__kindof OEFile *)file
{
    NSString *ext = file.fileExtension.lowercaseString;
    NSUInteger discStart = 0x0;

    if ([ext isEqualToString:@"ciso"]) {
        NSString *magic = [file readASCIIStringInRange:NSMakeRange(0, 4)];
        if ([magic isEqualToString:@"CISO"])
            discStart = 0x8000;
    } else if ([ext isEqualToString:@"rvz"] || [ext isEqualToString:@"wia"]) {
        discStart = 0x58;
    }

    NSString *gameID = [file readASCIIStringInRange:NSMakeRange(discStart, 6)];
    if (!gameID || gameID.length < 3)
        return nil;

    NSData *discData = [file readDataInRange:NSMakeRange(discStart + 0x6, 1)];
    uint8_t discByte = discData.length ? ((const uint8_t *)discData.bytes)[0] : 0;
    NSData *versionData = [file readDataInRange:NSMakeRange(discStart + 0x7, 1)];
    uint8_t versionByte = versionData.length ? ((const uint8_t *)versionData.bytes)[0] : 0;

    if (discByte > 0)
        gameID = [gameID stringByAppendingFormat:@"-DISC%d", discByte + 1];
    if (versionByte > 0)
        gameID = [gameID stringByAppendingFormat:@"-REV%d", versionByte];

    return gameID;
}

@end
