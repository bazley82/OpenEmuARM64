// Copyright (c) 2026, OpenEmuARM64 / bazley82
// Native Apple Silicon (ARM64) + Metal 2 OpenEmu Core Plugin for PCSX2

#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <OpenEmuBase/OEGameCore.h>
#import "OEPS2SystemResponderClient.h"

NS_ASSUME_NONNULL_BEGIN

OE_EXPORTED_CLASS
@interface PCSX2GameCore : OEGameCore <OEPS2SystemResponderClient>

@end

NS_ASSUME_NONNULL_END
