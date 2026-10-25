// VecXGL 1.2 (SDL/Win32 and SDL/Linux)
//
// This is a port of the vectrex emulator "vecx", by Valavan Manohararajah.
// Portions of this code copyright James Higgs 2005/2007.
// These portions are:
// 1. Ay38910 PSG (audio) emulation wave-buffering code.
// 2. Drawing of vectors using OpenGL.
//
// Comand-line parsing code gratefully borrowed from vecxsdl (Thomas Mathys).
// Key mapping and command-line options were also changed
// to be compatible with Thomas Mathys' vecxsdl.
//
// Other vecx ports by JH:
// - VecXPS2 (Playsyation 2)
// - VecXWin32 (Windows/DirectX) (unreleased)

#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include "vecx.h"
#include "bios.h"						// bios rom data
#include "wnoise.h"						// White noise waveform
#include "overlay.h"					// overlay texture info
#import "osint.h"
#import "VectrexGameCore.h"
#import "e8910.h"

//typedefs for integers
typedef uint8_t Uint8;
typedef uint16_t Uint16;

// AY38910 emulation stuff
extern unsigned snd_regs[16];
Uint8 AY_vol[3];
Uint16 AY_spufreq[3];
Uint16 AY_noisefreq;
Uint8 AY_tone_enable[3];
Uint8 AY_noise_enable[3];

//Audio buffer
Uint8 *pWave;

static const char* cartname = NULL;

static long screen_x = DEFAULT_WIDTH;
static long screen_y = DEFAULT_HEIGHT;
static long scl_factor;

//static long bytes_per_pixel;
static float VX_color_set[VECTREX_COLORS];
static float line_width = DEFAULT_LINEWIDTH;
static float overlay_transparency = DEFAULT_OVERLAYTRANSPARENCY;

// Global texture image info
TextureImage g_overlay;							// Storage For One Texture
extern int LoadTGA (char *filename);			// Loads A TGA File Into Memory

typedef struct {
    float position[2];
    float color[4];
} VectrexVertex;

typedef struct {
    float position[2];
    float texCoord[2];
    float color[4];
} OverlayVertex;

static id<MTLDevice> s_metalDevice = nil;
static id<MTLTexture> s_targetTexture = nil;
static id<MTLCommandQueue> s_commandQueue = nil;
static id<MTLRenderPipelineState> s_vectorPipeline = nil;
static id<MTLRenderPipelineState> s_vectorOverlayBlendPipeline = nil;
static id<MTLRenderPipelineState> s_overlayPipeline = nil;
static id<MTLSamplerState> s_overlaySampler = nil;
static id<MTLTexture> s_overlayTexture = nil;
static id<MTLBuffer> s_lineVertexBuffer = nil;
static id<MTLBuffer> s_pointVertexBuffer = nil;

static NSString *const kVectrexMetalShaderSource = @
"#include <metal_stdlib>\n"
"using namespace metal;\n"
"\n"
"struct VectrexVertexIn {\n"
"    packed_float2 position;\n"
"    packed_float4 color;\n"
"};\n"
"\n"
"struct VectrexVertexOut {\n"
"    float4 position [[position]];\n"
"    float4 color;\n"
"    float pointSize [[point_size]];\n"
"};\n"
"\n"
"vertex VectrexVertexOut vectrex_vector_vertex(\n"
"    const device VectrexVertexIn *vertices [[buffer(0)]],\n"
"    constant float &pointSize [[buffer(1)]],\n"
"    uint vid [[vertex_id]])\n"
"{\n"
"    VectrexVertexOut out;\n"
"    float2 pos = float2(vertices[vid].position);\n"
"    float ndcX = (pos.x / 33000.0f) * 2.0f - 1.0f;\n"
"    float ndcY = 1.0f - (pos.y / 41000.0f) * 2.0f;\n"
"    out.position = float4(ndcX, ndcY, 0.0f, 1.0f);\n"
"    out.color = float4(vertices[vid].color);\n"
"    out.pointSize = pointSize;\n"
"    return out;\n"
"}\n"
"\n"
"fragment float4 vectrex_vector_fragment(VectrexVertexOut in [[stage_in]])\n"
"{\n"
"    return in.color;\n"
"}\n"
"\n"
"struct OverlayVertexIn {\n"
"    packed_float2 position;\n"
"    packed_float2 texCoord;\n"
"    packed_float4 color;\n"
"};\n"
"\n"
"struct OverlayVertexOut {\n"
"    float4 position [[position]];\n"
"    float2 texCoord;\n"
"    float4 color;\n"
"};\n"
"\n"
"vertex OverlayVertexOut vectrex_overlay_vertex(\n"
"    const device OverlayVertexIn *vertices [[buffer(0)]],\n"
"    uint vid [[vertex_id]])\n"
"{\n"
"    OverlayVertexOut out;\n"
"    out.position = float4(float2(vertices[vid].position), 0.0f, 1.0f);\n"
"    out.texCoord = float2(vertices[vid].texCoord);\n"
"    out.color = float4(vertices[vid].color);\n"
"    return out;\n"
"}\n"
"\n"
"fragment float4 vectrex_overlay_fragment(\n"
"    OverlayVertexOut in [[stage_in]],\n"
"    texture2d<float> overlayTex [[texture(0)]],\n"
"    sampler overlaySampler [[sampler(0)]])\n"
"{\n"
"    return overlayTex.sample(overlaySampler, in.texCoord) * in.color;\n"
"}\n";

static void osint_uploadOverlayTextureIfNeeded(void)
{
    if (!s_metalDevice || g_overlay.width == 0 || g_overlay.height == 0 || g_overlay.imageData == NULL) {
        return;
    }

    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                    width:g_overlay.width
                                                                                   height:g_overlay.height
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageShaderRead;
    s_overlayTexture = [s_metalDevice newTextureWithDescriptor:desc];
    [s_overlayTexture replaceRegion:MTLRegionMake2D(0, 0, g_overlay.width, g_overlay.height)
                        mipmapLevel:0
                          withBytes:g_overlay.imageData
                        bytesPerRow:g_overlay.width * 4];
}

void osint_initMetal(id<MTLDevice> device, id<MTLTexture> targetTexture)
{
    s_metalDevice = device;
    s_targetTexture = targetTexture;
    if (!s_metalDevice) {
        return;
    }

    if (!s_commandQueue) {
        s_commandQueue = [s_metalDevice newCommandQueue];
    }

    if (!s_vectorPipeline) {
        NSError *error = nil;
        id<MTLLibrary> library = [s_metalDevice newLibraryWithSource:kVectrexMetalShaderSource options:nil error:&error];
        if (!library) {
            NSLog(@"[VecXGL] Failed to compile Metal shaders: %@", error);
            return;
        }

        id<MTLFunction> vecVert = [library newFunctionWithName:@"vectrex_vector_vertex"];
        id<MTLFunction> vecFrag = [library newFunctionWithName:@"vectrex_vector_fragment"];
        id<MTLFunction> ovlVert = [library newFunctionWithName:@"vectrex_overlay_vertex"];
        id<MTLFunction> ovlFrag = [library newFunctionWithName:@"vectrex_overlay_fragment"];

        MTLRenderPipelineDescriptor *vecDesc = [[MTLRenderPipelineDescriptor alloc] init];
        vecDesc.vertexFunction = vecVert;
        vecDesc.fragmentFunction = vecFrag;
        vecDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        vecDesc.colorAttachments[0].blendingEnabled = YES;
        vecDesc.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        vecDesc.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        vecDesc.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        vecDesc.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        s_vectorPipeline = [s_metalDevice newRenderPipelineStateWithDescriptor:vecDesc error:&error];

        vecDesc.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorDestinationColor;
        vecDesc.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
        vecDesc.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        vecDesc.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
        s_vectorOverlayBlendPipeline = [s_metalDevice newRenderPipelineStateWithDescriptor:vecDesc error:&error];

        MTLRenderPipelineDescriptor *ovlDesc = [[MTLRenderPipelineDescriptor alloc] init];
        ovlDesc.vertexFunction = ovlVert;
        ovlDesc.fragmentFunction = ovlFrag;
        ovlDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        ovlDesc.colorAttachments[0].blendingEnabled = NO;
        s_overlayPipeline = [s_metalDevice newRenderPipelineStateWithDescriptor:ovlDesc error:&error];

        MTLSamplerDescriptor *sampDesc = [[MTLSamplerDescriptor alloc] init];
        sampDesc.minFilter = MTLSamplerMinMagFilterLinear;
        sampDesc.magFilter = MTLSamplerMinMagFilterLinear;
        sampDesc.sAddressMode = MTLSamplerAddressModeClampToEdge;
        sampDesc.tAddressMode = MTLSamplerAddressModeClampToEdge;
        s_overlaySampler = [s_metalDevice newSamplerStateWithDescriptor:sampDesc];

        NSUInteger maxVertices = (NSUInteger)(2 * VECTOR_CNT);
        s_lineVertexBuffer = [s_metalDevice newBufferWithLength:maxVertices * sizeof(VectrexVertex)
                                                        options:MTLResourceStorageModeShared];
        s_pointVertexBuffer = [s_metalDevice newBufferWithLength:maxVertices * sizeof(VectrexVertex)
                                                         options:MTLResourceStorageModeShared];
    }

    if (g_overlay.width > 0 && !s_overlayTexture) {
        osint_uploadOverlayTextureIfNeeded();
    }

    if (s_targetTexture && s_commandQueue) {
        MTLRenderPassDescriptor *rpd = [MTLRenderPassDescriptor renderPassDescriptor];
        rpd.colorAttachments[0].texture = s_targetTexture;
        rpd.colorAttachments[0].loadAction = MTLLoadActionClear;
        rpd.colorAttachments[0].storeAction = MTLStoreActionStore;
        rpd.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
        id<MTLCommandBuffer> cmdBuf = [s_commandQueue commandBuffer];
        id<MTLRenderCommandEncoder> enc = [cmdBuf renderCommandEncoderWithDescriptor:rpd];
        [enc endEncoding];
        [cmdBuf commit];
    }
}

static void osint_updatescale (void)
{
	long sclx, scly;

	sclx = ALG_MAX_X / screen_x;
	scly = ALG_MAX_Y / screen_y;

	if (sclx > scly) {
		scl_factor = sclx;
	} else {
		scl_factor = scly;
	}
}

void openCart(const char *romName)
{
	FILE *cartfile;
	cartname = romName;
	cartfile = fopen (cartname, "rb");
    
	if (cartfile != NULL) {
        fread (cart, 1, sizeof (cart), cartfile);
        fclose (cartfile);
	}	
}


int osint_defaults (void)
{
	unsigned b;

	screen_x = DEFAULT_WIDTH;
	screen_y = DEFAULT_HEIGHT;

	osint_updatescale ();

	// JH - built-in bios
	memcpy(rom, bios_data, bios_data_size);

	/* the cart is empty by default */
	for (b = 0; b < sizeof (cart); b++) {
		cart[b] = 0;
	}
    
    e8910_init_sound();
    
    //initialize and zero audio buffer
    pWave = malloc(882);
    memset(pWave, 0, 882);
    
    g_overlay.width = 0;
    s_overlayTexture = nil;

	return 0;
}

// Load a custom vectrex bios rom
static void osint_load_bios(const char *filename) {

	FILE *f;

	f = fopen(filename, "rb");
	if (!f) {
		fprintf(stderr, "Can't open bios image (%s).\n", filename);
		exit(1);
	}

	if (sizeof(rom) != fread(rom, 1, sizeof(rom), f)) {
		fprintf(
			stderr,
			"%s is not a valid Vectrex BIOS.\n"
			"It's smaller than %lu bytes.\n",
			filename, sizeof(rom)
		);
		fclose(f);
		exit(1);
	}

	fclose(f);
}

static void osint_maskinfo (int mask, int *shift, int *precision)
{
	*shift = 0;

	while ((mask & 1L) == 0) {
		mask >>= 1;
		(*shift)++;
	}

	*precision = 0;

	while ((mask & 1L) != 0) {
		mask >>= 1;
		(*precision)++;
	}
}

void osint_gencolors (void)
{
	int c;

	for (c = 0; c < VECTREX_COLORS; c++) {
		VX_color_set[c] = (float)c / 128.0f;
		if (VX_color_set[c] > 1.0f) VX_color_set[c] = 1.0f;
	}
}

void osint_render (void)
{
	if (!s_metalDevice || !s_targetTexture || !s_commandQueue || !s_vectorPipeline) {
		return;
	}

	@autoreleasepool {
		MTLRenderPassDescriptor *rpd = [MTLRenderPassDescriptor renderPassDescriptor];
		rpd.colorAttachments[0].texture = s_targetTexture;
		rpd.colorAttachments[0].loadAction = MTLLoadActionClear;
		rpd.colorAttachments[0].storeAction = MTLStoreActionStore;
		rpd.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);

		id<MTLCommandBuffer> cmdBuf = [s_commandQueue commandBuffer];
		id<MTLRenderCommandEncoder> enc = [cmdBuf renderCommandEncoderWithDescriptor:rpd];

		MTLViewport vp = { 0.0, 0.0, (double)s_targetTexture.width, (double)s_targetTexture.height, 0.0, 1.0 };
		[enc setViewport:vp];

		BOOL hasOverlay = (g_overlay.width > 0 && s_overlayTexture != nil && s_overlayPipeline != nil);
		if (hasOverlay) {
			float alpha = overlay_transparency;
			float vTop = g_overlay.upsideDown ? 1.0f : 0.0f;
			float vBot = g_overlay.upsideDown ? 0.0f : 1.0f;

			OverlayVertex quad[6] = {
				{ {-1.0f,  1.0f}, {0.0f, vTop}, {alpha, alpha, alpha, 1.0f} },
				{ { 1.0f,  1.0f}, {1.0f, vTop}, {alpha, alpha, alpha, 1.0f} },
				{ {-1.0f, -1.0f}, {0.0f, vBot}, {alpha, alpha, alpha, 1.0f} },
				{ { 1.0f,  1.0f}, {1.0f, vTop}, {alpha, alpha, alpha, 1.0f} },
				{ { 1.0f, -1.0f}, {1.0f, vBot}, {alpha, alpha, alpha, 1.0f} },
				{ {-1.0f, -1.0f}, {0.0f, vBot}, {alpha, alpha, alpha, 1.0f} },
			};

			[enc setRenderPipelineState:s_overlayPipeline];
			[enc setVertexBytes:quad length:sizeof(quad) atIndex:0];
			[enc setFragmentTexture:s_overlayTexture atIndex:0];
			[enc setFragmentSamplerState:s_overlaySampler atIndex:0];
			[enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
		}

		long count = vector_draw_cnt;
		if (count > VECTOR_CNT) {
			count = VECTOR_CNT;
		}

		if (count > 0 && s_lineVertexBuffer && s_pointVertexBuffer) {
			VectrexVertex *lineVerts = (VectrexVertex *)[s_lineVertexBuffer contents];
			VectrexVertex *pointVerts = (VectrexVertex *)[s_pointVertexBuffer contents];

			for (long v = 0; v < count; v++) {
				float c = VX_color_set[vectors_draw[v].color];
				float x0 = (float)vectors_draw[v].x0;
				float y0 = (float)vectors_draw[v].y0;
				float x1 = (float)vectors_draw[v].x1;
				float y1 = (float)vectors_draw[v].y1;

				long idx = v * 2;
				lineVerts[idx].position[0] = x0;
				lineVerts[idx].position[1] = y0;
				lineVerts[idx].color[0] = c;
				lineVerts[idx].color[1] = c;
				lineVerts[idx].color[2] = c;
				lineVerts[idx].color[3] = 0.75f;

				lineVerts[idx + 1].position[0] = x1;
				lineVerts[idx + 1].position[1] = y1;
				lineVerts[idx + 1].color[0] = c;
				lineVerts[idx + 1].color[1] = c;
				lineVerts[idx + 1].color[2] = c;
				lineVerts[idx + 1].color[3] = 0.75f;

				pointVerts[idx].position[0] = x0;
				pointVerts[idx].position[1] = y0;
				pointVerts[idx].color[0] = c;
				pointVerts[idx].color[1] = c;
				pointVerts[idx].color[2] = c;
				pointVerts[idx].color[3] = 1.0f;

				pointVerts[idx + 1].position[0] = x1;
				pointVerts[idx + 1].position[1] = y1;
				pointVerts[idx + 1].color[0] = c;
				pointVerts[idx + 1].color[1] = c;
				pointVerts[idx + 1].color[2] = c;
				pointVerts[idx + 1].color[3] = 1.0f;
			}

			[enc setRenderPipelineState:(hasOverlay ? s_vectorOverlayBlendPipeline : s_vectorPipeline)];
			[enc setVertexBytes:&line_width length:sizeof(float) atIndex:1];

			[enc setVertexBuffer:s_lineVertexBuffer offset:0 atIndex:0];
			[enc drawPrimitives:MTLPrimitiveTypeLine vertexStart:0 vertexCount:(NSUInteger)(count * 2)];

			[enc setVertexBuffer:s_pointVertexBuffer offset:0 atIndex:0];
			[enc drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:(NSUInteger)(count * 2)];
		}

		[enc endEncoding];
		[cmdBuf commit];
	}
}

void osint_btnDown(OEVectrexButton btn) {
    switch(btn) {
        case OEVectrexButton1:
            snd_regs[14] &= ~0x01;
            break;
        case OEVectrexButton2:
            snd_regs[14] &= ~0x02;
            break;
        case OEVectrexButton3:
            snd_regs[14] &= ~0x04;
            break;
        case OEVectrexButton4:
            snd_regs[14] &= ~0x08;
            break;
        case OEVectrexAnalogUp:
            alg_jch1 = 0xFF;
            break;
        case OEVectrexAnalogDown:
            alg_jch1 = 0x00;
            break;
        case OEVectrexAnalogLeft:
            alg_jch0 = 0x00;
            break;
        case OEVectrexAnalogRight:
            alg_jch0 = 0xFF;
            break;
        default:
            break;
    }
}

void osint_btnUp(OEVectrexButton btn) {
    switch(btn) {
        case OEVectrexButton1:
            snd_regs[14] |= 0x01;
            break;
        case OEVectrexButton2:
            snd_regs[14] |= 0x02;
            break;
        case OEVectrexButton3:
            snd_regs[14] |= 0x04;
            break;
        case OEVectrexButton4:
            snd_regs[14] |= 0x08;
            break;
        case OEVectrexAnalogUp:
            alg_jch1 = 0x80;
            break;
        case OEVectrexAnalogDown:
            alg_jch1 = 0x80;
            break;
        case OEVectrexAnalogLeft:
            alg_jch0 = 0x80;
            break;
        case OEVectrexAnalogRight:
            alg_jch0 = 0x80;
            break;
        default:
            break;
    }
}

// load overlay and upload to Metal texture
void load_overlay(char *filename)
{
    if (!LoadTGA(filename))
    {
        return;
    }
    osint_uploadOverlayTextureIfNeeded();
}
