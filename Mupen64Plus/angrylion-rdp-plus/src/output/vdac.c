#include "vdac.h"
#include "screen.h"
#include "core/msg.h"

#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <dlfcn.h>
#import <Metal/Metal.h>

typedef void * (*ptr_VidExt_Metal_GetDevice)(void);
typedef void * (*ptr_VidExt_Metal_GetTexture)(void);

static ptr_VidExt_Metal_GetDevice fn_GetMetalDevice = NULL;
static ptr_VidExt_Metal_GetTexture fn_GetMetalTexture = NULL;

static id<MTLDevice> m_device = nil;
static id<MTLCommandQueue> m_commandQueue = nil;
static id<MTLRenderPipelineState> m_pipelineState = nil;
static id<MTLSamplerState> m_samplerState = nil;
static id<MTLTexture> m_srcTexture = nil;

static uint32_t m_tex_width = 0;
static uint32_t m_tex_height = 0;
static uint32_t m_tex_height_out = 0;
static enum vi_interp m_interp = VI_INTERP_LINEAR;

static const char *s_metalShaderSource =
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct VertOut {\n"
    "    float4 pos [[position]];\n"
    "    float2 uv;\n"
    "};\n"
    "vertex VertOut alp_vert(uint vid [[vertex_id]]) {\n"
    "    VertOut out;\n"
    "    out.uv = float2((vid << 1) & 2, vid & 2);\n"
    "    out.pos = float4(out.uv * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);\n"
    "    return out;\n"
    "}\n"
    "fragment float4 alp_frag(VertOut in [[stage_in]],\n"
    "                         texture2d<float> tex0 [[texture(0)]],\n"
    "                         sampler samp0 [[sampler(0)]]) {\n"
    "    return tex0.sample(samp0, in.uv);\n"
    "}\n";

static void ensure_metal_initialized(void)
{
    if (m_device != nil)
        return;

    if (!fn_GetMetalDevice)
        fn_GetMetalDevice = (ptr_VidExt_Metal_GetDevice)dlsym(RTLD_DEFAULT, "VidExt_Metal_GetDevice");
    if (!fn_GetMetalTexture)
        fn_GetMetalTexture = (ptr_VidExt_Metal_GetTexture)dlsym(RTLD_DEFAULT, "VidExt_Metal_GetTexture");

    if (fn_GetMetalDevice)
        m_device = (__bridge id<MTLDevice>)fn_GetMetalDevice();
    if (!m_device)
        m_device = MTLCreateSystemDefaultDevice();
    if (!m_device)
        return;

    m_commandQueue = [m_device newCommandQueue];

    NSError *err = nil;
    id<MTLLibrary> lib = [m_device newLibraryWithSource:[NSString stringWithUTF8String:s_metalShaderSource]
                                                options:nil
                                                  error:&err];
    if (!lib) {
        msg_error("Metal shader compile error: %s", err ? err.localizedDescription.UTF8String : "unknown");
        return;
    }

    MTLRenderPipelineDescriptor *pdesc = [[MTLRenderPipelineDescriptor alloc] init];
    pdesc.vertexFunction = [lib newFunctionWithName:@"alp_vert"];
    pdesc.fragmentFunction = [lib newFunctionWithName:@"alp_frag"];
    pdesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;

    m_pipelineState = [m_device newRenderPipelineStateWithDescriptor:pdesc error:&err];
    if (!m_pipelineState) {
        msg_error("Metal pipeline error: %s", err ? err.localizedDescription.UTF8String : "unknown");
    }

    MTLSamplerDescriptor *sdesc = [[MTLSamplerDescriptor alloc] init];
    MTLSamplerMinMagFilter filter = (m_interp == VI_INTERP_LINEAR) ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
    sdesc.minFilter = filter;
    sdesc.magFilter = filter;
    sdesc.sAddressMode = MTLSamplerAddressModeClampToEdge;
    sdesc.tAddressMode = MTLSamplerAddressModeClampToEdge;
    m_samplerState = [m_device newSamplerStateWithDescriptor:sdesc];
}

void vdac_init(struct n64video_config* config)
{
    screen_init(config);
    m_interp = config->vi.interp;
    ensure_metal_initialized();
}

void vdac_read(struct n64video_frame_buffer* fb, bool alpha)
{
    if (!m_srcTexture || m_tex_width == 0 || m_tex_height == 0) {
        fb->width = 0;
        fb->height = 0;
        fb->pitch = 0;
        return;
    }

    fb->width = m_tex_width;
    fb->height = m_tex_height;
    fb->pitch = fb->width;

    if (fb->pixels) {
        if (alpha) {
            [m_srcTexture getBytes:fb->pixels
                       bytesPerRow:fb->pitch * 4
                        fromRegion:MTLRegionMake2D(0, 0, m_tex_width, m_tex_height)
                       mipmapLevel:0];
        } else {
            uint8_t *tmp = (uint8_t *)malloc(m_tex_width * m_tex_height * 4);
            if (tmp) {
                [m_srcTexture getBytes:tmp
                           bytesPerRow:m_tex_width * 4
                            fromRegion:MTLRegionMake2D(0, 0, m_tex_width, m_tex_height)
                           mipmapLevel:0];
                uint8_t *dst = (uint8_t *)fb->pixels;
                for (uint32_t i = 0; i < m_tex_width * m_tex_height; i++) {
                    dst[i * 3 + 0] = tmp[i * 4 + 0];
                    dst[i * 3 + 1] = tmp[i * 4 + 1];
                    dst[i * 3 + 2] = tmp[i * 4 + 2];
                }
                free(tmp);
            }
        }
    }
}

void vdac_write(struct n64video_frame_buffer* fb)
{
    @autoreleasepool {
        ensure_metal_initialized();
        if (!m_device || fb->width == 0 || fb->height == 0)
            return;

        bool buffer_size_changed = m_tex_width != fb->width || m_tex_height != fb->height || m_srcTexture == nil;

        if (buffer_size_changed) {
            m_tex_width = fb->width;
            m_tex_height = fb->height;

            MTLTextureDescriptor *tdesc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                             width:m_tex_width
                                                                                            height:m_tex_height
                                                                                         mipmapped:NO];
            tdesc.usage = MTLTextureUsageShaderRead;
            m_srcTexture = [m_device newTextureWithDescriptor:tdesc];
        }

        if (m_srcTexture && fb->pixels) {
            [m_srcTexture replaceRegion:MTLRegionMake2D(0, 0, m_tex_width, m_tex_height)
                            mipmapLevel:0
                              withBytes:fb->pixels
                            bytesPerRow:fb->pitch * sizeof(struct n64video_pixel)];
        }

        m_tex_height_out = fb->height_out;
    }
}

void vdac_sync(bool valid)
{
    @autoreleasepool {
        ensure_metal_initialized();

        int32_t win_width = 0;
        int32_t win_height = 0;
        int32_t win_x = 0;
        int32_t win_y = 0;

        screen_adjust(m_tex_width, m_tex_height_out, &win_width, &win_height, &win_x, &win_y);

        if (win_width <= 0 || win_height <= 0) {
            return;
        }

        if (!valid || !m_srcTexture || !m_pipelineState || !m_commandQueue) {
            screen_update();
            return;
        }

        id<MTLTexture> targetTex = fn_GetMetalTexture ? (__bridge id<MTLTexture>)fn_GetMetalTexture() : nil;
        if (!targetTex) {
            screen_update();
            return;
        }

        win_width = (int32_t)targetTex.width;
        win_height = (int32_t)targetTex.height;
        win_x = 0;
        win_y = 0;

        if (m_tex_width > 0 && m_tex_height_out > 0) {
            int32_t hw = m_tex_height_out * win_width;
            int32_t wh = m_tex_width * win_height;

            if (hw > wh) {
                int32_t w_max = wh / (int32_t)m_tex_height_out;
                win_x += (win_width - w_max) / 2;
                win_width = w_max;
            } else if (hw < wh) {
                int32_t h_max = hw / (int32_t)m_tex_width;
                win_y += (win_height - h_max) / 2;
                win_height = h_max;
            }
        }

        id<MTLCommandBuffer> cmdBuf = [m_commandQueue commandBuffer];
        MTLRenderPassDescriptor *rpd = [MTLRenderPassDescriptor renderPassDescriptor];
        rpd.colorAttachments[0].texture = targetTex;
        rpd.colorAttachments[0].loadAction = MTLLoadActionClear;
        rpd.colorAttachments[0].storeAction = MTLStoreActionStore;
        rpd.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);

        id<MTLRenderCommandEncoder> enc = [cmdBuf renderCommandEncoderWithDescriptor:rpd];
        [enc setViewport:(MTLViewport){(double)win_x, (double)win_y, (double)win_width, (double)win_height, 0.0, 1.0}];
        [enc setRenderPipelineState:m_pipelineState];
        [enc setFragmentTexture:m_srcTexture atIndex:0];
        [enc setFragmentSamplerState:m_samplerState atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [enc endEncoding];

        [cmdBuf commit];
        [cmdBuf waitUntilCompleted];

        screen_update();
    }
}

void vdac_close(void)
{
    m_tex_width = 0;
    m_tex_height = 0;
    m_tex_height_out = 0;

    m_srcTexture = nil;
    m_samplerState = nil;
    m_pipelineState = nil;
    m_commandQueue = nil;
    m_device = nil;

    screen_close();
}

