/*
 Copyright (c) 2024, OpenEmu Team

 Redistribution and use in source and binary forms, with or without
 modification, are permitted provided that the following conditions are met:
     * Redistributions of source code must retain the above copyright
       notice, this list of conditions and the following disclaimer.
     * Redistributions in binary form must reproduce the above copyright
       notice, this list of conditions and the following disclaimer in the
       documentation and/or other materials provided with the distribution.
     * Neither the name of the OpenEmu Team nor the
       names of its contributors may be used to endorse or promote products
       derived from this software without specific prior written permission.

 THIS SOFTWARE IS PROVIDED BY OpenEmu Team ''AS IS'' AND ANY
 EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
 WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
 DISCLAIMED. IN NO EVENT SHALL OpenEmu Team BE LIABLE FOR ANY
 DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
 (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
  LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
 ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
  SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */

#import "OEGameControllerDeviceHandler.h"
#import "OEDeviceManager_Internal.h"
#import "OEControllerDescription.h"
#import "OEHIDEvent_Internal.h"

// Custom cookies for GCController elements
typedef NS_ENUM(NSUInteger, OEGCElementCookie) {
    OEGCElementCookieMenu = 100,
    OEGCElementCookieOptions,
    OEGCElementCookieHome,
    OEGCElementCookieButtonA,
    OEGCElementCookieButtonB,
    OEGCElementCookieButtonX,
    OEGCElementCookieButtonY,
    OEGCElementCookieLeftShoulder,
    OEGCElementCookieRightShoulder,
    OEGCElementCookieLeftTrigger,
    OEGCElementCookieRightTrigger,
    OEGCElementCookieLeftThumbstickButton,
    OEGCElementCookieRightThumbstickButton,
    OEGCElementCookieDpadUp,
    OEGCElementCookieDpadDown,
    OEGCElementCookieDpadLeft,
    OEGCElementCookieDpadRight,
    OEGCElementCookieLeftThumbstickX,
    OEGCElementCookieLeftThumbstickY,
    OEGCElementCookieRightThumbstickX,
    OEGCElementCookieRightThumbstickY,
};

@implementation OEGameControllerDeviceHandler {
    NSUInteger _deviceIdentifier;
}

- (instancetype)initWithController:(GCController *)controller
{
    self = [super initWithDeviceDescription:nil];
    if (self) {
        _controller = controller;
        _deviceIdentifier = [_controller hash];
    }
    return self;
}

- (NSUInteger)deviceIdentifier
{
    return _deviceIdentifier;
}

- (NSString *)uniqueIdentifier
{
    return [NSString stringWithFormat:@"GC-%p", _controller];
}

- (NSString *)product
{
    return _controller.vendorName ?: @"Unknown Game Controller";
}

- (void)setUpControllerDescription:(OEControllerDescription *)description usingRepresentation:(NSDictionary *)controlRepresentations
{
    // For GCController, we rely on the standardized layout provided by GameController.framework.
    // We don't necessarily need a complex mapping from the database for the basic controls.
}

- (BOOL)connect
{
    __weak OEGameControllerDeviceHandler *weakSelf = self;
    
    _controller.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *gamepad, GCControllerElement *element) {
        [weakSelf OE_handleExtendedGamepadElement:element];
    };
    
    _controller.microGamepad.valueChangedHandler = ^(GCMicroGamepad *gamepad, GCControllerElement *element) {
        [weakSelf OE_handleMicroGamepadElement:element];
    };
    
    return YES;
}

- (void)disconnect
{
    _controller.extendedGamepad.valueChangedHandler = nil;
    _controller.microGamepad.valueChangedHandler = nil;
}

- (void)OE_handleExtendedGamepadElement:(GCControllerElement *)element
{
    GCExtendedGamepad *gamepad = _controller.extendedGamepad;
    NSTimeInterval timestamp = [NSDate timeIntervalSinceReferenceDate];
    OEDeviceManager *dm = [OEDeviceManager sharedDeviceManager];
    
    OEHIDEvent *event = nil;
    
    if (element == gamepad.buttonA) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:0 state:gamepad.buttonA.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieButtonA];
    else if (element == gamepad.buttonB) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:1 state:gamepad.buttonB.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieButtonB];
    else if (element == gamepad.buttonX) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:2 state:gamepad.buttonX.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieButtonX];
    else if (element == gamepad.buttonY) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:3 state:gamepad.buttonY.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieButtonY];
    
    else if (element == gamepad.leftShoulder) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:4 state:gamepad.leftShoulder.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieLeftShoulder];
    else if (element == gamepad.rightShoulder) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:5 state:gamepad.rightShoulder.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieRightShoulder];
    
    else if (element == gamepad.leftTrigger) event = [OEHIDEvent axisEventWithDeviceHandler:self timestamp:timestamp axis:OEHIDEventAxisAccelerator value:gamepad.leftTrigger.value cookie:OEGCElementCookieLeftTrigger];
    else if (element == gamepad.rightTrigger) event = [OEHIDEvent axisEventWithDeviceHandler:self timestamp:timestamp axis:OEHIDEventAxisBrake value:gamepad.rightTrigger.value cookie:OEGCElementCookieRightTrigger];
    
    else if (element == gamepad.dpad.up) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:10 state:gamepad.dpad.up.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieDpadUp];
    else if (element == gamepad.dpad.down) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:11 state:gamepad.dpad.down.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieDpadDown];
    else if (element == gamepad.dpad.left) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:12 state:gamepad.dpad.left.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieDpadLeft];
    else if (element == gamepad.dpad.right) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:13 state:gamepad.dpad.right.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieDpadRight];
    
    else if (element == gamepad.leftThumbstick) {
        [dm deviceHandler:self didReceiveEvent:[OEHIDEvent axisEventWithDeviceHandler:self timestamp:timestamp axis:OEHIDEventAxisX value:gamepad.leftThumbstick.xAxis.value cookie:OEGCElementCookieLeftThumbstickX]];
        [dm deviceHandler:self didReceiveEvent:[OEHIDEvent axisEventWithDeviceHandler:self timestamp:timestamp axis:OEHIDEventAxisY value:-gamepad.leftThumbstick.yAxis.value cookie:OEGCElementCookieLeftThumbstickY]];
        return;
    }
    else if (element == gamepad.rightThumbstick) {
        [dm deviceHandler:self didReceiveEvent:[OEHIDEvent axisEventWithDeviceHandler:self timestamp:timestamp axis:OEHIDEventAxisRx value:gamepad.rightThumbstick.xAxis.value cookie:OEGCElementCookieRightThumbstickX]];
        [dm deviceHandler:self didReceiveEvent:[OEHIDEvent axisEventWithDeviceHandler:self timestamp:timestamp axis:OEHIDEventAxisRy value:-gamepad.rightThumbstick.yAxis.value cookie:OEGCElementCookieRightThumbstickY]];
        return;
    }
    
    else if (@available(macOS 10.15, *)) {
        if (element == gamepad.leftThumbstickButton) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:6 state:gamepad.leftThumbstickButton.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieLeftThumbstickButton];
        else if (element == gamepad.rightThumbstickButton) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:7 state:gamepad.rightThumbstickButton.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieRightThumbstickButton];
        else if (element == gamepad.buttonMenu) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:8 state:gamepad.buttonMenu.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieMenu];
        else if (element == gamepad.buttonOptions) event = [OEHIDEvent buttonEventWithDeviceHandler:self timestamp:timestamp buttonNumber:9 state:gamepad.buttonOptions.isPressed ? OEHIDEventStateOn : OEHIDEventStateOff cookie:OEGCElementCookieOptions];
    }
    
    if (event) [dm deviceHandler:self didReceiveEvent:event];
}

- (void)OE_handleMicroGamepadElement:(GCControllerElement *)element
{
    // Implement microGamepad (Apple Remote) if needed
}

@end
