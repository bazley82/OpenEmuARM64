// Copyright (c) 2024, OpenEmu Team
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//     * Redistributions of source code must retain the above copyright
//       notice, this list of conditions and the following disclaimer.
//     * Redistributions in binary form must reproduce the above copyright
//       notice, this list of conditions and the following disclaimer in the
//       documentation and/or other materials provided with the distribution.
//     * Neither the name of the OpenEmu Team nor the
//       names of its contributors may be used to endorse or promote products
//       derived from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY OpenEmu Team ''AS IS'' AND ANY
// EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
// WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
// DISCLAIMED. IN NO EVENT SHALL OpenEmu Team BE LIABLE FOR ANY
// DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
// (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
// LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
// ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

import Foundation
import Metal
#if canImport(MetalFX)
import MetalFX
#endif

@available(macOS 13.0, iOS 16.0, *)
public class MTLFXUpscaler {
    private let device: MTLDevice
    #if canImport(MetalFX)
    private var spatialScaler: MTLFXSpatialScaler?
    #endif
    
    public let inputWidth: Int
    public let inputHeight: Int
    public let outputWidth: Int
    public let outputHeight: Int
    public let colorFormat: MTLPixelFormat
    
    public init?(device: MTLDevice, inputSize: CGSize, outputSize: CGSize, pixelFormat: MTLPixelFormat = .bgra8Unorm) {
        self.device = device
        self.inputWidth = Int(inputSize.width)
        self.inputHeight = Int(inputSize.height)
        self.outputWidth = Int(outputSize.width)
        self.outputHeight = Int(outputSize.height)
        self.colorFormat = pixelFormat
        
        #if canImport(MetalFX)
        let desc = MTLFXSpatialScalerDescriptor()
        desc.inputWidth = inputWidth
        desc.inputHeight = inputHeight
        desc.outputWidth = outputWidth
        desc.outputHeight = outputHeight
        desc.colorTextureFormat = pixelFormat
        desc.outputTextureFormat = pixelFormat
        desc.colorProcessingMode = .perceptual
        
        guard MTLFXSpatialScalerDescriptor.supportsDevice(device) else { return nil }
        
        self.spatialScaler = desc.makeSpatialScaler(device: device)
        #else
        return nil
        #endif
    }
    
    public func upscale(commandBuffer: MTLCommandBuffer, inputTexture: MTLTexture, outputTexture: MTLTexture) {
        #if canImport(MetalFX)
        guard let spatialScaler = spatialScaler else { return }
        
        spatialScaler.colorTexture = inputTexture
        spatialScaler.outputTexture = outputTexture
        spatialScaler.encode(commandBuffer: commandBuffer)
        #endif
    }
}
