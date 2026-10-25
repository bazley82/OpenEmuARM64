#define Component MacComponent
#define Debugger MacDebugger
#import <Metal/Metal.h>
#import <Foundation/Foundation.h>
#undef Component
#undef Debugger

#include "metal_ContextImpl.h"
#include <Graphics/Parameters.h>
#include <Graphics/ColorBufferReader.h>
#include <Graphics/PixelBuffer.h>
#include <Graphics/FramebufferTextureFormats.h>
#include <Graphics/ShaderProgram.h>
#include <DisplayWindow.h>
#include <FrameBuffer.h>
#include <DepthBuffer.h>
#include <Textures.h>
#include <NoiseTexture.h>
#include <ZlutTexture.h>
#include <PaletteTexture.h>
#include <Combiner.h>
#include <Config.h>
#include <N64.h>
#include <RSP.h>
#include <RDP.h>
#include <GBI.h>
#include <gSP.h>
#include <gDP.h>
#include <VI.h>
#include <Debugger.h>
#include <mupenplus/GLideN64_mupenplus.h>

#include <unordered_map>
#include <vector>
#include <cstring>
#include <cmath>
#include <algorithm>
#include <dlfcn.h>
#include <execinfo.h>

static void* (*s_pfnVidExt_Metal_GetDevice)(void) = nullptr;
static void* (*s_pfnVidExt_Metal_GetTexture)(void) = nullptr;

static void* Call_VidExt_Metal_GetDevice() {
	if (s_pfnVidExt_Metal_GetDevice == nullptr) {
		s_pfnVidExt_Metal_GetDevice = reinterpret_cast<void*(*)(void)>(dlsym(RTLD_DEFAULT, "VidExt_Metal_GetDevice"));
	}
	return s_pfnVidExt_Metal_GetDevice ? s_pfnVidExt_Metal_GetDevice() : nullptr;
}

static void* Call_VidExt_Metal_GetTexture() {
	if (s_pfnVidExt_Metal_GetTexture == nullptr) {
		s_pfnVidExt_Metal_GetTexture = reinterpret_cast<void*(*)(void)>(dlsym(RTLD_DEFAULT, "VidExt_Metal_GetTexture"));
	}
	return s_pfnVidExt_Metal_GetTexture ? s_pfnVidExt_Metal_GetTexture() : nullptr;
}

template<typename T>
static inline T clampVal(T val, T low, T high) {
	return std::max(low, std::min(val, high));
}

/*===========================================================================
 * 1. graphics::* Parameter Constants (replaces opengl_Parameters.cpp)
 *===========================================================================*/
namespace graphics {

	namespace colorFormat {
		ColorFormatParam RED_GREEN_BLUE(1u);
		ColorFormatParam RGBA(2u);
		ColorFormatParam RG(3u);
		ColorFormatParam RED(4u);
		ColorFormatParam DEPTH(5u);
		ColorFormatParam LUMINANCE(6u);
	}

	namespace internalcolorFormat {
		InternalColorFormatParam NOCOLOR(0u);
		InternalColorFormatParam RGB8(1u);
		InternalColorFormatParam RGBA8(2u);
		InternalColorFormatParam RGBA4(3u);
		InternalColorFormatParam RGB5_A1(4u);
		InternalColorFormatParam RG(5u);
		InternalColorFormatParam R16F(6u);
		InternalColorFormatParam DEPTH(7u);
		InternalColorFormatParam RG32F(8u);
		InternalColorFormatParam LUMINANCE(9u);
		InternalColorFormatParam COLOR_INDEX8(10u);
	}

	namespace datatype {
		DatatypeParam UNSIGNED_BYTE(1u);
		DatatypeParam UNSIGNED_SHORT(2u);
		DatatypeParam UNSIGNED_INT(3u);
		DatatypeParam FLOAT(4u);
		DatatypeParam UNSIGNED_SHORT_5_6_5(5u);
		DatatypeParam UNSIGNED_SHORT_5_5_5_1(6u);
		DatatypeParam UNSIGNED_SHORT_4_4_4_4(7u);
	}

	namespace textureTarget {
		TextureTargetParam TEXTURE_2D(1u);
		TextureTargetParam TEXTURE_2D_MULTISAMPLE(2u);
		TextureTargetParam RENDERBUFFER(3u);
		TextureTargetParam TEXTURE_EXTERNAL(4u);
	}

	namespace bufferTarget {
		BufferTargetParam FRAMEBUFFER(1u);
		BufferTargetParam DRAW_FRAMEBUFFER(2u);
		BufferTargetParam READ_FRAMEBUFFER(3u);
	}

	namespace bufferAttachment {
		BufferAttachmentParam COLOR_ATTACHMENT0(1u);
		BufferAttachmentParam COLOR_ATTACHMENT1(2u);
		BufferAttachmentParam COLOR_ATTACHMENT2(3u);
		BufferAttachmentParam DEPTH_ATTACHMENT(4u);
	}

	namespace enable {
		EnableParam BLEND(1u);
		EnableParam CULL_FACE(2u);
		EnableParam DEPTH_TEST(3u);
		EnableParam DEPTH_CLAMP(4u);
		EnableParam CLIP_DISTANCE0(5u);
		EnableParam DITHER(6u);
		EnableParam POLYGON_OFFSET_FILL(7u);
		EnableParam SCISSOR_TEST(8u);
	}

	namespace textureIndices {
		TextureUnitParam Tex[2] = { 0u, 1u };
		TextureUnitParam NoiseTex(2u);
		TextureUnitParam DepthTex(3u);
		TextureUnitParam ZLUTTex(4u);
		TextureUnitParam PaletteTex(5u);
		TextureUnitParam MSTex[2] = { 6u, 7u };
	}

	namespace textureImageUnits {
		ImageUnitParam DepthZ(2u);
		ImageUnitParam DepthDeltaZ(3u);
	}

	namespace textureImageAccessMode {
		ImageAccessModeParam READ_ONLY(1u);
		ImageAccessModeParam WRITE_ONLY(2u);
		ImageAccessModeParam READ_WRITE(3u);
	}

	namespace textureParameters {
		TextureParam FILTER_NEAREST(1u);
		TextureParam FILTER_LINEAR(2u);
		TextureParam FILTER_NEAREST_MIPMAP_NEAREST(3u);
		TextureParam FILTER_LINEAR_MIPMAP_NEAREST(4u);
		TextureParam WRAP_CLAMP_TO_EDGE(5u);
		TextureParam WRAP_REPEAT(6u);
		TextureParam WRAP_MIRRORED_REPEAT(7u);
	}

	namespace cullMode {
		CullModeParam FRONT(1u);
		CullModeParam BACK(2u);
		CullModeParam FRONT_AND_BACK(3u);
	}

	namespace compare {
		CompareParam LEQUAL(1u);
		CompareParam LESS(2u);
		CompareParam ALWAYS(3u);
	}

	namespace blend {
		BlendParam ZERO(0u);
		BlendParam ONE(1u);
		BlendParam SRC_ALPHA(2u);
		BlendParam DST_ALPHA(3u);
		BlendParam ONE_MINUS_SRC_ALPHA(4u);
		BlendParam CONSTANT_ALPHA(5u);
		BlendParam ONE_MINUS_CONSTANT_ALPHA(6u);
		BlendParam SRC1_COLOR(7u);
		BlendParam ONE_MINUS_SRC1_COLOR(8u);
		BlendParam SRC1_ALPHA(9u);
		BlendParam ONE_MINUS_SRC1_ALPHA(10u);
	}

	namespace drawmode {
		DrawModeParam TRIANGLES(1u);
		DrawModeParam TRIANGLE_STRIP(2u);
		DrawModeParam LINES(3u);
	}

	namespace blitMask {
		BlitMaskParam COLOR_BUFFER(1u);
		BlitMaskParam DEPTH_BUFFER(2u);
		BlitMaskParam STENCIL_BUFFER(4u);
	}

} // namespace graphics

/*===========================================================================
 * 2. DisplayWindowMupen64plus (replaces mupen64plus_DisplayWindow.cpp)
 *===========================================================================*/
class DisplayWindowMupen64plus : public DisplayWindow
{
public:
	DisplayWindowMupen64plus() = default;

private:
	bool _start() override
	{
		CoreVideo_Init();
		m_bFullscreen = config.video.fullscreen > 0;
		m_screenWidth = config.video.windowedWidth;
		m_screenHeight = config.video.windowedHeight;
		if (m_screenWidth == 0) m_screenWidth = 640;
		if (m_screenHeight == 0) m_screenHeight = 480;
		_setBufferSize();

		const m64p_video_mode mode = m_bFullscreen ? M64VIDEO_FULLSCREEN : M64VIDEO_WINDOWED;
		if (CoreVideo_SetVideoMode(m_screenWidth, m_screenHeight, 0, mode, (m64p_video_flags)0) != M64ERR_SUCCESS)
			return false;
		return true;
	}

	void _stop() override
	{
		CoreVideo_Quit();
	}

	void _restart() override
	{
		if (m_resizeWidth == 0 || m_resizeHeight == 0)
			return;
		m_screenWidth = m_resizeWidth;
		m_screenHeight = m_resizeHeight;
		m_width = m_screenWidth;
		m_height = m_screenHeight;
		const m64p_video_mode mode = m_bFullscreen ? M64VIDEO_FULLSCREEN : M64VIDEO_WINDOWED;
		CoreVideo_SetVideoMode(m_screenWidth, m_screenHeight, 0, mode, (m64p_video_flags)0);
	}

	void _swapBuffers() override
	{
		if (metal::ContextImpl::current() != nullptr) {
			metal::ContextImpl::current()->presentDefaultFramebuffer();
		}
		if (renderCallback != nullptr) {
			(*renderCallback)((gDP.changed & CHANGED_CPU_FB_WRITE) == 0 ? 1 : 0);
		}
		CoreVideo_GL_SwapBuffers();
	}

	void _saveScreenshot() override {}
	void _saveBufferContent(graphics::ObjectHandle /*_fbo*/, CachedTexture* /*_pTexture*/) override {}

	bool _resizeWindow() override
	{
		m_bFullscreen = false;
		m_width = m_screenWidth = m_resizeWidth;
		m_height = m_screenHeight = m_resizeHeight;
		if (CoreVideo_ResizeWindow(m_screenWidth, m_screenHeight) != M64ERR_SUCCESS) {
			m_width = m_screenWidth = config.video.windowedWidth;
			m_height = m_screenHeight = config.video.windowedHeight;
			return false;
		}
		_setBufferSize();
		return true;
	}

	void _changeWindow() override
	{
		CoreVideo_ToggleFullScreen();
	}

	void _readScreen(void **_pDest, long *_pWidth, long *_pHeight) override
	{
		*_pWidth = m_width;
		*_pHeight = m_height;
		*_pDest = malloc(m_height * m_width * 3);
		if (*_pDest == nullptr)
			return;
		if (metal::ContextImpl::current() != nullptr) {
			std::vector<u8> rgba(m_width * m_height * 4, 0);
			graphics::ObjectHandle colorTex = metal::ContextImpl::current()->getFramebufferColorTexture(graphics::ObjectHandle::defaultFramebuffer);
			metal::ContextImpl::current()->readTexturePixels(colorTex, 0, 0, m_width, m_height,
				graphics::colorFormat::RGBA, graphics::datatype::UNSIGNED_BYTE, rgba.data(), rgba.size(), true);
			u8 * dst = static_cast<u8*>(*_pDest);
			for (u32 y = 0; y < m_height; ++y) {
				for (u32 x = 0; x < m_width; ++x) {
					const size_t srcIdx = (y * m_width + x) * 4;
					const size_t dstIdx = (y * m_width + x) * 3;
					dst[dstIdx + 0] = rgba[srcIdx + 0];
					dst[dstIdx + 1] = rgba[srcIdx + 1];
					dst[dstIdx + 2] = rgba[srcIdx + 2];
				}
			}
		}
	}

	void _readScreen2(void * _dest, int * _width, int * _height, int /*_front*/) override
	{
		if (_width == nullptr || _height == nullptr)
			return;
		*_width = m_screenWidth;
		*_height = m_screenHeight;
		if (_dest == nullptr)
			return;
		if (metal::ContextImpl::current() != nullptr) {
			std::vector<u8> rgba(m_screenWidth * m_screenHeight * 4, 0);
			graphics::ObjectHandle colorTex = metal::ContextImpl::current()->getFramebufferColorTexture(graphics::ObjectHandle::defaultFramebuffer);
			metal::ContextImpl::current()->readTexturePixels(colorTex, 0, 0, m_screenWidth, m_screenHeight,
				graphics::colorFormat::RGBA, graphics::datatype::UNSIGNED_BYTE, rgba.data(), rgba.size(), true);
			u8 *pBufferData = rgba.data();
			u8 *pDest = static_cast<u8*>(_dest);
			for (u32 y = 0; y < m_screenHeight; ++y) {
				u8 *ptr = pBufferData + ((m_screenHeight - y - 1) * m_screenWidth * 4);
				for (u32 x = 0; x < m_screenWidth; ++x) {
					pDest[x * 3] = ptr[0];
					pDest[x * 3 + 1] = ptr[1];
					pDest[x * 3 + 2] = ptr[2];
					ptr += 4;
				}
				pDest += m_screenWidth * 3;
			}
		}
	}

	graphics::ObjectHandle _getDefaultFramebuffer() override
	{
		return graphics::ObjectHandle::null;
	}
};

DisplayWindow & DisplayWindow::get()
{
	static DisplayWindowMupen64plus video;
	return video;
}

/*===========================================================================
 * 3. Metal Shaders (MSL) & Uniform Structures
 *===========================================================================*/
namespace metal {

enum class MetalShaderMode : int32_t {
	Combiner = 0,
	DepthFog = 1,
	TexrectDrawerDraw = 2,
	TexrectDrawerClear = 3,
	TexrectUpscaleCopy = 4,
	TexrectColorAndDepthUpscaleCopy = 5,
	TexrectDownscaleCopy = 6,
	TexrectColorAndDepthDownscaleCopy = 7,
	GammaCorrection = 8,
	FXAA = 9,
	TextDrawer = 10
};

struct MetalVertex {
	float x, y, z, w;
	float r, g, b, a;
	float s0, t0;
	float s1, t1;
	float modify[4];
	float bc0, bc1;
	float numLights;
	float isRect;
};

struct MetalStageOp {
	int32_t op;
	int32_t param1;
	int32_t param2;
	int32_t param3;
};

struct MetalCombinerStage {
	int32_t numOps;
	int32_t pad[3];
	MetalStageOp ops[6];
};

struct MetalUniforms {
	// Vertex & Transform
	int32_t uIsRect;
	int32_t uFlipY;
	int32_t uTexturePersp;
	int32_t uTextureFilterMode;
	int32_t uFogUsage;
	int32_t uScreenSpaceTriangle;
	float uClipRatio;
	int32_t uClampMode;

	float uFogScale[2];
	float uScreenCoordsScale[2];
	float uTexScale[2];
	float uScreenScale[2];

	float uTexOffset0[2];
	float uTexOffset1[2];
	float uCacheScale0[2];
	float uCacheScale1[2];
	float uCacheOffset0[2];
	float uCacheOffset1[2];
	float uCacheShiftScale0[2];
	float uCacheShiftScale1[2];
	int32_t uCacheFrameBuffer[2];
	float uDepthScale[2];

	float uRectColor[4];
	float uFogColor[4];
	float uCenterColor[4];
	float uScaleColor[4];
	float uBlendColor[4];
	float uEnvColor[4];
	float uPrimColor[4];

	float uPrimLod;
	float uK4;
	float uK5;
	float uPrimDepth;

	int32_t uCycleType;
	int32_t uEnableAlphaTest;
	int32_t uAlphaCvgSel;
	int32_t uCvgXAlpha;
	float uAlphaTestValue;
	int32_t uAlphaCompareMode;
	int32_t uAlphaDitherMode;
	int32_t uColorDitherMode;

	int32_t uDepthSource;
	int32_t uRenderTarget;
	int32_t uCvgDest;
	int32_t uBlendAlphaMode;

	int32_t uFbMonochrome[2];
	int32_t uFbFixedAlpha[2];

	float uTexWrap0[2];
	float uTexWrap1[2];
	float uTexClamp0[2];
	float uTexClamp1[2];
	float uTexWrapEn0[2];
	float uTexWrapEn1[2];
	float uTexClampEn0[2];
	float uTexClampEn1[2];
	float uTexMirrorEn0[2];
	float uTexMirrorEn1[2];
	float uTexSize0[2];
	float uTexSize1[2];

	int32_t uBilerp[2];
	int32_t uTextureFormat[2];
	int32_t uTextureConvert;
	int32_t uBilinearMode;
	int32_t uEnableLegacyBlending;
	int32_t uEnableFragmentDepthWrite;
	int32_t uConvertParams[4];

	int32_t uBlendMux1[4];
	int32_t uBlendMux2[4];
	int32_t uForceBlendCycle1;
	int32_t uForceBlendCycle2;
	float uMinLod;
	int32_t uMaxTile;

	int32_t uEnableLod;
	int32_t uTextureDetail;
	int32_t uUsesTile0;
	int32_t uUsesTile1;

	int32_t uUsesTexture;
	int32_t uUsesLOD;
	int32_t uUsesHwLighting;
	int32_t uShaderMode;

	int32_t uSignExtendColorC;
	int32_t uSignExtendColorABD;
	int32_t uSignExtendAlphaC;
	int32_t uSignExtendAlphaABD;

	int32_t uNumColorStages;
	int32_t uNumAlphaStages;
	float uGammaCorrectionLevel;
	float uPolygonOffset;

	float uSpecialTexSize[2];
	float uPadSpecial[2];
	float uTextColor[4];

	float uLightDirection[8][4];
	float uLightColor[8][4];

	MetalCombinerStage colorStages[2];
	MetalCombinerStage alphaStages[2];
};

static NSString * const kGLideN64MetalShaderSource = @R"MSL(
#include <metal_stdlib>
using namespace metal;

struct MetalVertex {
	float4 position;
	float4 color;
	float2 texCoord0;
	float2 texCoord1;
	float4 modify;
	float2 baryCoords;
	float numLights;
	float isRect;
};

struct MetalStageOp {
	int op;
	int param1;
	int param2;
	int param3;
};

struct MetalCombinerStage {
	int numOps;
	int pad0;
	int pad1;
	int pad2;
	MetalStageOp ops[6];
};

struct MetalUniforms {
	int uIsRect;
	int uFlipY;
	int uTexturePersp;
	int uTextureFilterMode;
	int uFogUsage;
	int uScreenSpaceTriangle;
	float uClipRatio;
	int uClampMode;

	float2 uFogScale;
	float2 uScreenCoordsScale;
	float2 uTexScale;
	float2 uScreenScale;

	float2 uTexOffset0;
	float2 uTexOffset1;
	float2 uCacheScale0;
	float2 uCacheScale1;
	float2 uCacheOffset0;
	float2 uCacheOffset1;
	float2 uCacheShiftScale0;
	float2 uCacheShiftScale1;
	int2 uCacheFrameBuffer;
	float2 uDepthScale;

	float4 uRectColor;
	float4 uFogColor;
	float4 uCenterColor;
	float4 uScaleColor;
	float4 uBlendColor;
	float4 uEnvColor;
	float4 uPrimColor;

	float uPrimLod;
	float uK4;
	float uK5;
	float uPrimDepth;

	int uCycleType;
	int uEnableAlphaTest;
	int uAlphaCvgSel;
	int uCvgXAlpha;
	float uAlphaTestValue;
	int uAlphaCompareMode;
	int uAlphaDitherMode;
	int uColorDitherMode;

	int uDepthSource;
	int uRenderTarget;
	int uCvgDest;
	int uBlendAlphaMode;

	int2 uFbMonochrome;
	int2 uFbFixedAlpha;

	float2 uTexWrap0;
	float2 uTexWrap1;
	float2 uTexClamp0;
	float2 uTexClamp1;
	float2 uTexWrapEn0;
	float2 uTexWrapEn1;
	float2 uTexClampEn0;
	float2 uTexClampEn1;
	float2 uTexMirrorEn0;
	float2 uTexMirrorEn1;
	float2 uTexSize0;
	float2 uTexSize1;

	int2 uBilerp;
	int2 uTextureFormat;
	int uTextureConvert;
	int uBilinearMode;
	int uEnableLegacyBlending;
	int uEnableFragmentDepthWrite;
	int4 uConvertParams;

	int4 uBlendMux1;
	int4 uBlendMux2;
	int uForceBlendCycle1;
	int uForceBlendCycle2;
	float uMinLod;
	int uMaxTile;

	int uEnableLod;
	int uTextureDetail;
	int uUsesTile0;
	int uUsesTile1;

	int uUsesTexture;
	int uUsesLOD;
	int uUsesHwLighting;
	int uShaderMode;

	int uSignExtendColorC;
	int uSignExtendColorABD;
	int uSignExtendAlphaC;
	int uSignExtendAlphaABD;

	int uNumColorStages;
	int uNumAlphaStages;
	float uGammaCorrectionLevel;
	float uPolygonOffset;

	float2 uSpecialTexSize;
	float2 uPadSpecial;
	float4 uTextColor;

	float4 uLightDirection[8];
	float4 uLightColor[8];

	MetalCombinerStage colorStages[2];
	MetalCombinerStage alphaStages[2];
};

struct VSOut {
	float4 position [[position]];
	float4 vShadeColor;
	float4 vShadeColorNoperspective [[center_no_perspective]];
	float2 vTexCoord0;
	float2 vTexCoord1;
	float2 vLodTexCoord;
	float vNumLights;
	float4 vBaryCoords;
};

static inline float2 calcTexCoord(float2 texCoord, int idx, constant MetalUniforms & u) {
	float2 shiftScale = (idx == 0) ? u.uCacheShiftScale0 : u.uCacheShiftScale1;
	float2 texOffset  = (idx == 0) ? u.uTexOffset0 : u.uTexOffset1;
	float2 cacheOff   = (idx == 0) ? u.uCacheOffset0 : u.uCacheOffset1;
	float2 cacheScale = (idx == 0) ? u.uCacheScale0 : u.uCacheScale1;
	int cacheFB       = (idx == 0) ? u.uCacheFrameBuffer.x : u.uCacheFrameBuffer.y;

	float2 texCoordOut = texCoord * shiftScale;
	texCoordOut -= texOffset;
	texCoordOut += cacheOff;
	if (u.uTextureFilterMode != 0 && cacheFB != 0)
		texCoordOut -= float2(0.5);
	return texCoordOut * cacheScale;
}

vertex VSOut gliden64_vertex(
	const device MetalVertex * vertices [[buffer(0)]],
	constant MetalUniforms & u [[buffer(1)]],
	uint vid [[vertex_id]])
{
	VSOut out;
	MetalVertex v = vertices[vid];
	float4 pos = v.position;

	if (u.uIsRect != 0 || v.isRect > 0.5f) {
		out.vShadeColor = u.uRectColor;
		out.vShadeColorNoperspective = u.uRectColor;
		out.vTexCoord0 = v.texCoord0;
		out.vTexCoord1 = v.texCoord1;
		out.vLodTexCoord = v.texCoord0;
		out.vNumLights = 0.0f;
		out.vBaryCoords = float4(v.baryCoords, float2(1.0f) - v.baryCoords);
		if (u.uIsRect != 2) {
			pos.y = -pos.y;
		}
	} else {
		out.vShadeColor = v.color;
		out.vShadeColorNoperspective = v.color;
		float2 texCoord = v.texCoord0 * u.uTexScale;
		if (u.uTexturePersp == 0 && v.modify.z == 0.0f)
			texCoord *= 0.5f;
		out.vTexCoord0 = calcTexCoord(texCoord, 0, u);
		out.vTexCoord1 = calcTexCoord(texCoord, 1, u);
		out.vLodTexCoord = texCoord;
		out.vNumLights = v.numLights;

		if (any(v.modify != float4(0.0f))) {
			if (v.modify.x != 0.0f) {
				pos.xy = pos.xy * u.uScreenCoordsScale + float2(-1.0f, 1.0f);
				pos.xy *= pos.w;
			}
			if (v.modify.y != 0.0f) {
				pos.z *= pos.w;
			}
			if (v.modify.w != 0.0f) {
				out.vNumLights = 0.0f;
			}
		}
		// In Metal, the hardware viewport transform Y_window = (1 - Y_clip) / 2 * H + originY
		// already maps NDC Y = +1.0 to row 0 (top of window). Unlike OpenGL (which maps NDC +1.0
		// to row H), Metal requires NO shader Y-inversion on 3D geometry.
		if (u.uFogUsage > 0) {
			float fp;
			if (v.position.z < -v.position.w && v.modify.y == 0.0f)
				fp = -u.uFogScale.x + u.uFogScale.y;
			else
				fp = (v.position.z / v.position.w) * u.uFogScale.x + u.uFogScale.y;
			fp = clamp(fp, 0.0f, 1.0f);
			if (u.uFogUsage == 1)
				out.vShadeColor.a = fp;
			else
				out.vShadeColor.rgb = float3(fp);
			out.vShadeColorNoperspective = out.vShadeColor;
		}
		out.vBaryCoords = float4(v.baryCoords, 1.0f - v.baryCoords.x - v.baryCoords.y, 0.5f);
		pos.zw *= float2(u.uClipRatio);
		pos.z = 0.5f * (pos.z + pos.w);
	}

	out.position = pos;
	return out;
}

static inline float glsl_mod(float x, float y) {
	return x - y * floor(x / y);
}

static inline float2 glsl_mod2(float2 x, float2 y) {
	return x - y * floor(x / y);
}

static inline float3 glsl_mod3(float3 x, float3 y) {
	return x - y * floor(x / y);
}

static inline float4 glsl_mod4(float4 x, float4 y) {
	return x - y * floor(x / y);
}

static inline float wrap1(float x, float low, float high) {
	return glsl_mod(x - low, high - low) + low;
}

static inline float3 wrap3(float3 x, float low, float high) {
	return glsl_mod3(x - float3(low), float3(high - low)) + float3(low);
}

static inline float4 wrap4(float4 x, float low, float high) {
	return glsl_mod4(x - float4(low), float4(high - low)) + float4(low);
}

static inline float2 clampWrapMirror(float2 vTexCoord, float2 vWrap, float2 vClamp,
									 float2 vWrapEn, float2 vClampEn, float2 vMirrorEn)
{
	float2 texCoord = vTexCoord;
	float2 clampedCoord = clamp(texCoord, float2(0.0f), vClamp);
	texCoord += vClampEn * (clampedCoord - texCoord);
	float2 needMirror = step(vWrap, glsl_mod2(texCoord, 2.0f * vWrap));
	float2 invertedCoord = glsl_mod2(-texCoord - float2(1.0f), vWrap);
	texCoord += vMirrorEn * needMirror * (invertedCoord - texCoord);
	float2 wrappedCoord = glsl_mod2(texCoord, vWrap);
	texCoord += vWrapEn * (wrappedCoord - texCoord);
	return texCoord;
}

static inline float2 wrap2D(float2 tc, float2 size) {
	float2 safeSize = max(size, float2(1.0f));
	float divs = floor(tc.x / safeSize.x);
	float divt = floor((tc.y + divs) / safeSize.y);
	return float2(tc.x - divs * safeSize.x, tc.y + divs - divt * safeSize.y);
}

static inline void textureEngine(float2 texCoord, float2 uWrap, float2 uClamp,
								 float2 uWrapEn, float2 uClampEn, float2 uMirrorEn, float2 uSize,
								 thread float2 (&tcData)[5])
{
	float2 intPart = floor(texCoord);
	float2 tc00 = clampWrapMirror(intPart, uWrap, uClamp, uWrapEn, uClampEn, uMirrorEn);
	float2 tc11 = clampWrapMirror(intPart + float2(1.0f, 1.0f), uWrap, uClamp, uWrapEn, uClampEn, uMirrorEn);
	tcData[0] = wrap2D(tc00, uSize);
	tcData[3] = wrap2D(tc11, uSize);
	tcData[1] = float2(tcData[0].x, tcData[3].y);
	tcData[2] = float2(tcData[3].x, tcData[0].y);
	tcData[4] = texCoord - intPart;
}

static inline float4 safeTexelFetch(texture2d<float> tex, int2 coord, uint lod = 0) {
	int w = int(tex.get_width(lod));
	int h = int(tex.get_height(lod));
	if (w <= 0 || h <= 0) return float4(0.0f);
	uint2 c = uint2(clamp(coord.x, 0, w - 1), clamp(coord.y, 0, h - 1));
	return tex.read(c, lod);
}

static inline float4 readTexFiltered(texture2d<float> tex, thread float2 (&tcData)[5],
									 int fbMonochrome, int fbFixedAlpha, float2 fragPos,
									 constant MetalUniforms & u)
{
	float4 res;
	if (fbMonochrome == 3) {
		res = safeTexelFetch(tex, int2(fragPos), 0);
	} else if (u.uCycleType >= 2 || u.uTextureFilterMode == 0) {
		res = safeTexelFetch(tex, int2(tcData[0]), 0);
	} else {
		float4 c00 = safeTexelFetch(tex, int2(tcData[0]), 0);
		float4 c01 = safeTexelFetch(tex, int2(tcData[1]), 0);
		float4 c10 = safeTexelFetch(tex, int2(tcData[2]), 0);
		float4 c11 = safeTexelFetch(tex, int2(tcData[3]), 0);
		if (u.uBilinearMode == 0) {
			// 3-point texture filtering
			float bottomRightTri = step(1.0f, tcData[4].x + tcData[4].y);
			float4 c0 = c00 + tcData[4].x * (c10 - c00) + tcData[4].y * (c01 - c00);
			float4 c1 = c11 + (1.0f - tcData[4].x) * (c01 - c11) + (1.0f - tcData[4].y) * (c10 - c11);
			res = c0 + bottomRightTri * (c1 - c0);
		} else {
			// Standard bilinear
			float4 c0 = c00 + tcData[4].x * (c10 - c00);
			float4 c1 = c01 + tcData[4].x * (c11 - c01);
			res = c0 + tcData[4].y * (c1 - c0);
		}
	}
	if (fbMonochrome == 1) {
		res = float4(res.r);
	} else if (fbMonochrome == 2) {
		res.rgb = float3(dot(float3(0.2126f, 0.7152f, 0.0722f), res.rgb));
	} else if (fbMonochrome == 3) {
		res.rgb = float3(dot(float3(0.2126f, 0.7152f, 0.0722f), res.rgb));
		res.a = 0.0f;
	}
	if (fbFixedAlpha == 1) {
		res.a = 0.825f;
	}
	return res;
}

static inline float4 yuvConvert(float4 src, int format, int4 k) {
	int4 icolor = int4(src * 255.0f);
	if (format == 1)
		icolor.rg -= 128;
	int4 iconvert;
	iconvert.r = icolor.b + (k.x * icolor.g + 128) / 256;
	iconvert.g = icolor.b + (k.y * icolor.r + k.z * icolor.g + 128) / 256;
	iconvert.b = icolor.b + (k.w * icolor.r + 128) / 256;
	iconvert.a = icolor.b;
	return float4(iconvert) / 255.0f;
}

static inline float snoise(texture2d<float> noiseTex, float2 fragPos, float2 screenScale) {
	uint w = noiseTex.get_width(0);
	uint h = noiseTex.get_height(0);
	if (w == 0 || h == 0) return 0.0f;
	float2 pos = fragPos / max(screenScale, float2(0.001f));
	uint2 coord = uint2(uint(abs(fmod(pos.x, float(w)))), uint(abs(fmod(pos.y, float(h)))));
	return noiseTex.read(coord, 0).r;
}

static inline float3 evalColorInput(int param, float4 combined_color, float4 readtex0, float4 readtex1,
									float4 vec_color, float lod_frac, float noiseVal, constant MetalUniforms & u)
{
	switch (param) {
	case 0:  return combined_color.rgb;
	case 1:  return readtex0.rgb;
	case 2:  return readtex1.rgb;
	case 3:  return u.uPrimColor.rgb;
	case 4:  return vec_color.rgb;
	case 5:  return u.uEnvColor.rgb;
	case 6:  return u.uCenterColor.rgb;
	case 7:  return u.uScaleColor.rgb;
	case 8:  return float3(combined_color.a);
	case 9:  return float3(readtex0.a);
	case 10: return float3(readtex1.a);
	case 11: return float3(u.uPrimColor.a);
	case 12: return float3(vec_color.a);
	case 13: return float3(u.uEnvColor.a);
	case 14: return float3(lod_frac);
	case 15: return float3(u.uPrimLod);
	case 16: return float3(0.5f + 0.5f * noiseVal);
	case 17: return float3(u.uK4);
	case 18: return float3(u.uK5);
	case 19: return float3(1.0f);
	case 20: return float3(0.0f);
	case 21: return float3(0.5f);
	default: return float3(0.0f);
	}
}

static inline float evalAlphaInput(int param, float4 combined_color, float4 readtex0, float4 readtex1,
								   float4 vec_color, float lod_frac, float noiseVal, constant MetalUniforms & u)
{
	switch (param) {
	case 0:  return combined_color.a;
	case 1:  return readtex0.a;
	case 2:  return readtex1.a;
	case 3:  return u.uPrimColor.a;
	case 4:  return vec_color.a;
	case 5:  return u.uEnvColor.a;
	case 6:  return u.uCenterColor.a;
	case 7:  return u.uScaleColor.a;
	case 8:  return combined_color.a;
	case 9:  return readtex0.a;
	case 10: return readtex1.a;
	case 11: return u.uPrimColor.a;
	case 12: return vec_color.a;
	case 13: return u.uEnvColor.a;
	case 14: return lod_frac;
	case 15: return u.uPrimLod;
	case 16: return 0.5f + 0.5f * noiseVal;
	case 17: return u.uK4;
	case 18: return u.uK5;
	case 19: return 1.0f;
	case 20: return 0.0f;
	case 21: return 0.5f;
	default: return 0.0f;
	}
}

static inline float3 runColorStage(constant MetalCombinerStage & stage, float4 combined_color,
								   float4 readtex0, float4 readtex1, float4 vec_color,
								   float lod_frac, float noiseVal, constant MetalUniforms & u)
{
	float3 acc = float3(0.0f);
	for (int i = 0; i < stage.numOps; ++i) {
		MetalStageOp op = stage.ops[i];
		float3 v1 = evalColorInput(op.param1, combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u);
		if (op.op == 0) { // LOAD
			acc = v1;
		} else if (op.op == 1) { // SUB
			acc -= v1;
		} else if (op.op == 2) { // MUL
			acc *= v1;
		} else if (op.op == 3) { // ADD
			acc += v1;
		} else if (op.op == 4) { // INTER: mix(param2, param1, param3)
			float3 v2 = evalColorInput(op.param2, combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u);
			float3 v3 = evalColorInput(op.param3, combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u);
			acc = mix(v2, v1, v3);
		}
	}
	return acc;
}

static inline float runAlphaStage(constant MetalCombinerStage & stage, float4 combined_color,
								  float4 readtex0, float4 readtex1, float4 vec_color,
								  float lod_frac, float noiseVal, constant MetalUniforms & u)
{
	float acc = 0.0f;
	for (int i = 0; i < stage.numOps; ++i) {
		MetalStageOp op = stage.ops[i];
		float v1 = evalAlphaInput(op.param1, combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u);
		if (op.op == 0) { // LOAD
			acc = v1;
		} else if (op.op == 1) { // SUB
			acc -= v1;
		} else if (op.op == 2) { // MUL
			acc *= v1;
		} else if (op.op == 3) { // ADD
			acc += v1;
		} else if (op.op == 4) { // INTER: mix(param2, param1, param3)
			float v2 = evalAlphaInput(op.param2, combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u);
			float v3 = evalAlphaInput(op.param3, combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u);
			acc = mix(v2, v1, v3);
		}
	}
	return acc;
}

struct FSOutColor {
	float4 fragColor [[color(0)]];
};

struct FSOutColorDepth {
	float4 fragColor [[color(0)]];
	float fragDepth [[depth(any)]];
};

static inline float4 evaluateSpecialOrCombiner(
	VSOut in,
	constant MetalUniforms & u,
	texture2d<float> uTex0,
	texture2d<float> uTex1,
	texture2d<float> uTexNoise,
	texture2d<float> uDepthTex,
	texture2d<uint>  uZlutImage,
	texture2d<uint>  uTlutImage,
	sampler smp0,
	sampler smp1,
	thread float & outDepth,
	thread bool & outWriteDepth)
{
	outWriteDepth = false;
	outDepth = in.position.z;

	// Special Shader Modes
	if (u.uShaderMode == 1) {
		// DepthFog (ShadowMapShader)
		int2 coord = int2(in.position.xy);
		float bufZ = safeTexelFetch(uTex0, coord, 0).r;
		int iZ = (bufZ > 0.999f) ? 262143 : int(floor(bufZ * 262143.0f));
		int y0 = clamp(iZ / 512, 0, 511);
		int x0 = iZ - 512 * y0;
		uint iN64z = uZlutImage.read(uint2(clamp(x0, 0, 511), clamp(y0, 0, 511)), 0).r;
		float n64z = clamp(float(iN64z) / 65532.0f, 0.0f, 1.0f);
		int index = min(255, int(n64z * 255.0f));
		uint iAlpha = uTlutImage.read(uint2(clamp(index, 0, 255), 0), 0).r;
		return float4(u.uFogColor.rgb, float(iAlpha >> 8) / 255.0f);
	}
	if (u.uShaderMode == 2) {
		// TexrectDrawerDraw
		float4 uTestColor = float4(4.0f / 255.0f, 2.0f / 255.0f, 1.0f / 255.0f, 0.0f);
		float4 c = uTex0.sample(smp0, in.vTexCoord0);
		if (all(abs(c - uTestColor) < float4(1.0f / 512.0f)))
			discard_fragment();
		if (u.uEnableAlphaTest != 0 && !(c.a > 0.0f))
			discard_fragment();
		float2 texSize = float2(max(uTex0.get_width(), 1u), max(uTex0.get_height(), 1u));
		float2 offset = fract(in.vTexCoord0 * texSize - float2(0.5f));
		offset -= step(1.0f, offset.x + offset.y);
		float4 c0 = uTex0.sample(smp0, in.vTexCoord0 - offset / texSize);
		if (all(abs(c0 - uTestColor) < float4(1.0f / 512.0f))) c0 = c;
		float4 c1 = uTex0.sample(smp0, in.vTexCoord0 - float2(offset.x - sign(offset.x), offset.y) / texSize);
		if (all(abs(c1 - uTestColor) < float4(1.0f / 512.0f))) c1 = c;
		float4 c2 = uTex0.sample(smp0, in.vTexCoord0 - float2(offset.x, offset.y - sign(offset.y)) / texSize);
		if (all(abs(c2 - uTestColor) < float4(1.0f / 512.0f))) c2 = c;
		float4 fragColor = c0 + abs(offset.x) * (c1 - c0) + abs(offset.y) * (c2 - c0);
		if (u.uEnableFragmentDepthWrite != 0) {
			outDepth = u.uPrimDepth;
			outWriteDepth = true;
		}
		return fragColor;
	}
	if (u.uShaderMode == 3) {
		// TexrectDrawerClear
		return float4(4.0f / 255.0f, 2.0f / 255.0f, 1.0f / 255.0f, 0.0f);
	}
	if (u.uShaderMode == 4 || u.uShaderMode == 6) {
		// TexrectUpscaleCopy / TexrectDownscaleCopy
		return uTex0.sample(smp0, in.vTexCoord0);
	}
	if (u.uShaderMode == 5 || u.uShaderMode == 7) {
		// TexrectColorAndDepthUpscaleCopy / TexrectColorAndDepthDownscaleCopy
		outDepth = uTex1.sample(smp1, in.vTexCoord0).r;
		outWriteDepth = true;
		return uTex0.sample(smp0, in.vTexCoord0);
	}
	if (u.uShaderMode == 8) {
		// GammaCorrection
		float4 c = uTex0.sample(smp0, in.vTexCoord0);
		float g = max(u.uGammaCorrectionLevel, 0.01f);
		c.rgb = pow(max(c.rgb, float3(0.0f)), float3(1.0f / g));
		return c;
	}
	if (u.uShaderMode == 9) {
		// FXAA
		return uTex0.sample(smp0, in.vTexCoord0);
	}
	if (u.uShaderMode == 10) {
		// TextDrawer
		float r = uTex0.sample(smp0, in.vTexCoord0).r;
		return pow(max(r, 0.0f), 1.0f / 1.8f) * u.uTextColor;
	}

	// Mode 0: N64 Combiner Shader
	float fragDepth = (u.uDepthSource != 0)
		? u.uPrimDepth
		: clamp((in.position.z * 2.0f - 1.0f) * u.uDepthScale.x + u.uDepthScale.y, 0.0f, 1.0f);

	float4 shadeColor = (u.uScreenSpaceTriangle == 0) ? in.vShadeColor : in.vShadeColorNoperspective;
	float cvg = 1.0f;

	float4 readtex0 = float4(0.0f);
	float4 readtex1 = float4(0.0f);
	float lod_frac = 0.0f;

	if (u.uUsesTexture != 0) {
		float2 tcData0[5];
		float2 tcData1[5];
		if (u.uUsesTile0 != 0 || u.uUsesLOD != 0) {
			textureEngine(in.vTexCoord0, u.uTexWrap0, u.uTexClamp0, u.uTexWrapEn0, u.uTexClampEn0, u.uTexMirrorEn0, u.uTexSize0, tcData0);
		}
		if (u.uUsesTile1 != 0 || u.uUsesLOD != 0) {
			textureEngine(in.vTexCoord1, u.uTexWrap1, u.uTexClamp1, u.uTexWrapEn1, u.uTexClampEn1, u.uTexMirrorEn1, u.uTexSize1, tcData1);
		}

		if (u.uUsesLOD != 0) {
			readtex0 = readTexFiltered(uTex0, tcData0, u.uFbMonochrome.x, u.uFbFixedAlpha.x, in.position.xy, u);
			readtex1 = readTexFiltered(uTex1, tcData1, u.uFbMonochrome.y, u.uFbFixedAlpha.y, in.position.xy, u);
			if (u.uEnableLod == 0) {
				lod_frac = (u.uMaxTile == 0) ? 1.0f : u.uMinLod;
			} else {
				float fMaxTile = float(u.uMaxTile);
				float2 dx = abs(dfdx(in.vLodTexCoord)) * u.uScreenScale;
				float lod = max(dx.x, dx.y);
				bool magnify = lod < 1.0f;
				float lod_tile = magnify ? 0.0f : floor(log2(max(floor(lod), 1.0f)));
				bool distant = lod > 128.0f || lod_tile >= fMaxTile;
				lod_frac = fract(lod / exp2(lod_tile));
				if (magnify) lod_frac = max(lod_frac, u.uMinLod);
				if (u.uTextureDetail == 0) {
					if (distant) lod_frac = 1.0f;
					else if (magnify) lod_frac = 0.0f;
				}
				if (magnify && ((u.uTextureDetail & 1) != 0))
					lod_frac = 1.0f - lod_frac;
				if (u.uMaxTile == 0) {
					if ((u.uTextureDetail & 2) == 0) readtex1 = readtex0;
					else if (!magnify) readtex0 = readtex1;
				}
			}
		} else {
			if (u.uCycleType < 2) {
				if (u.uUsesTile0 != 0) {
					if (u.uBilerp.x == 0) {
						readtex0 = safeTexelFetch(uTex0, int2(tcData0[0]), 0);
						readtex0 = yuvConvert(readtex0, u.uTextureFormat.x, u.uConvertParams);
					} else {
						readtex0 = readTexFiltered(uTex0, tcData0, u.uFbMonochrome.x, u.uFbFixedAlpha.x, in.position.xy, u);
					}
				}
				if (u.uUsesTile1 != 0) {
					if (u.uBilerp.y == 0) {
						float4 src1 = (u.uTextureConvert != 0) ? readtex0 : safeTexelFetch(uTex1, int2(tcData1[0]), 0);
						readtex1 = yuvConvert(src1, u.uTextureFormat.y, u.uConvertParams);
					} else {
						readtex1 = readTexFiltered(uTex1, tcData1, u.uFbMonochrome.y, u.uFbFixedAlpha.y, in.position.xy, u);
					}
				}
			} else {
				readtex0 = readTexFiltered(uTex0, tcData0, u.uFbMonochrome.x, u.uFbFixedAlpha.x, in.position.xy, u);
			}
		}
	}

	float3 input_color = shadeColor.rgb;
	if (u.uUsesHwLighting != 0) {
		int nLights = int(floor(in.vNumLights + 0.5f));
		if (nLights > 0 && nLights < 8) {
			input_color = u.uLightColor[nLights].rgb;
			for (int i = 0; i < nLights; ++i) {
				float intensity = max(dot(shadeColor.rgb, u.uLightDirection[i].xyz), 0.0f);
				input_color += intensity * u.uLightColor[i].rgb;
			}
			input_color = clamp(input_color, 0.0f, 1.0f);
		}
	}
	float4 vec_color = float4(input_color, shadeColor.a);
	float noiseVal = snoise(uTexNoise, in.position.xy, u.uScreenScale);

	float4 combined_color = float4(0.0f);
	float alpha1 = runAlphaStage(u.alphaStages[0], combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u);
	if (u.uSignExtendAlphaC != 0)
		alpha1 = wrap1(alpha1, -1.01f, 1.01f);
	else if (u.uSignExtendAlphaABD != 0)
		alpha1 = wrap1(alpha1, -0.51f, 1.51f);

	if (u.uCycleType < 3 && u.uEnableAlphaTest != 0) {
		float alphaTestValue = (u.uAlphaCompareMode == 3) ? noiseVal : u.uAlphaTestValue;
		float alphaValue = clamp(alpha1, 0.0f, 1.0f);
		if (alphaValue < alphaTestValue)
			discard_fragment();
	}

	float3 color1 = runColorStage(u.colorStages[0], combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u);
	if (u.uSignExtendColorC != 0)
		color1 = wrap3(color1, -1.01f, 1.01f);
	else if (u.uSignExtendColorABD != 0)
		color1 = wrap3(color1, -0.51f, 1.51f);

	float4 cmbRes;
	if (u.uCycleType == 1) {
		// G_CYC_2CYCLE
		combined_color = float4(color1, alpha1);
		float alpha2 = (u.uNumAlphaStages == 2)
			? runAlphaStage(u.alphaStages[1], combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u)
			: alpha1;
		if (u.uCvgXAlpha != 0 && alpha2 < 0.125f)
			discard_fragment();
		float3 color2 = (u.uNumColorStages == 2)
			? runColorStage(u.colorStages[1], combined_color, readtex0, readtex1, vec_color, lod_frac, noiseVal, u)
			: color1;
		cmbRes = float4(color2, alpha2);
	} else {
		if (u.uCycleType < 3 && u.uCvgXAlpha != 0 && alpha1 < 0.125f)
			discard_fragment();
		cmbRes = float4(color1, alpha1);
	}

	float4 clampedColor = (u.uCycleType <= 1)
		? clamp(wrap4(cmbRes, -0.51f, 1.51f), 0.0f, 1.0f)
		: clamp(cmbRes, 0.0f, 1.0f);

	if (u.uCycleType <= 1) {
		if (u.uCvgXAlpha != 0) cvg *= clampedColor.a;
		if (u.uAlphaCvgSel != 0) clampedColor.a = cvg;
	}

	float4 fragColor = clampedColor;
	if (u.uEnableLegacyBlending == 0) {
		if (u.uCycleType <= 1) {
			float4 muxPM[4] = { clampedColor, float4(0.0f), u.uBlendColor, u.uFogColor };
			float muxA[4] = { clampedColor.a, u.uFogColor.a, shadeColor.a, 0.0f };
			int m1a = clamp(u.uBlendMux1.x, 0, 3);
			int m1b = clamp(u.uBlendMux1.y, 0, 3);
			int m2a = clamp(u.uBlendMux1.z, 0, 3);
			int m2b = clamp(u.uBlendMux1.w, 0, 3);
			float muxa = muxA[m1b];
			float muxB[4] = { 1.0f - muxa, 1.0f, 1.0f, 0.0f };
			float muxb = muxB[m2b];
			float4 srcColor1 = (u.uForceBlendCycle1 != 0)
				? clamp(muxPM[m1a] * muxa + muxPM[m2a] * muxb, 0.0f, 1.0f)
				: muxPM[m1a];

			if (u.uCycleType == 1) {
				muxPM[0] = srcColor1;
				int c2_m1a = clamp(u.uBlendMux2.x, 0, 3);
				int c2_m1b = clamp(u.uBlendMux2.y, 0, 3);
				int c2_m2a = clamp(u.uBlendMux2.z, 0, 3);
				int c2_m2b = clamp(u.uBlendMux2.w, 0, 3);
				muxa = muxA[c2_m1b];
				muxB[0] = 1.0f - muxa;
				muxb = muxB[c2_m2b];
				float4 srcColor2 = (u.uForceBlendCycle2 != 0)
					? clamp(muxPM[c2_m1a] * muxa + muxPM[c2_m2a] * muxb, 0.0f, 1.0f)
					: muxPM[c2_m1a];
				fragColor = float4(srcColor2.rgb, clampedColor.a);
			} else {
				fragColor = float4(srcColor1.rgb, clampedColor.a);
			}
		}
	} else {
		if (u.uFogUsage == 1)
			fragColor.rgb = mix(fragColor.rgb, u.uFogColor.rgb, in.vShadeColor.a);
	}

	if (u.uEnableFragmentDepthWrite != 0) {
		if (u.uRenderTarget != 0) {
			if (u.uRenderTarget > 1) {
				int2 coord = int2(in.position.xy);
				if (fragDepth >= safeTexelFetch(uDepthTex, coord, 0).r)
					discard_fragment();
			}
			fragDepth = fragColor.r;
		}
		outDepth = fragDepth;
		outWriteDepth = true;
	}

	return fragColor;
}

fragment FSOutColor gliden64_fragment_color(
	VSOut in [[stage_in]],
	constant MetalUniforms & u [[buffer(1)]],
	texture2d<float> uTex0 [[texture(0)]],
	texture2d<float> uTex1 [[texture(1)]],
	texture2d<float> uTexNoise [[texture(2)]],
	texture2d<float> uDepthTex [[texture(3)]],
	texture2d<uint>  uZlutImage [[texture(4)]],
	texture2d<uint>  uTlutImage [[texture(5)]],
	sampler smp0 [[sampler(0)]],
	sampler smp1 [[sampler(1)]])
{
	float outDepth = in.position.z;
	bool outWriteDepth = false;
	FSOutColor out;
	out.fragColor = evaluateSpecialOrCombiner(in, u, uTex0, uTex1, uTexNoise, uDepthTex, uZlutImage, uTlutImage, smp0, smp1, outDepth, outWriteDepth);
	return out;
}

fragment FSOutColorDepth gliden64_fragment_depth(
	VSOut in [[stage_in]],
	constant MetalUniforms & u [[buffer(1)]],
	texture2d<float> uTex0 [[texture(0)]],
	texture2d<float> uTex1 [[texture(1)]],
	texture2d<float> uTexNoise [[texture(2)]],
	texture2d<float> uDepthTex [[texture(3)]],
	texture2d<uint>  uZlutImage [[texture(4)]],
	texture2d<uint>  uTlutImage [[texture(5)]],
	sampler smp0 [[sampler(0)]],
	sampler smp1 [[sampler(1)]])
{
	float outDepth = in.position.z;
	bool outWriteDepth = false;
	FSOutColorDepth out;
	out.fragColor = evaluateSpecialOrCombiner(in, u, uTex0, uTex1, uTexNoise, uDepthTex, uZlutImage, uTlutImage, smp0, smp1, outDepth, outWriteDepth);
	out.fragDepth = outDepth;
	return out;
}
)MSL";

/*===========================================================================
 * 4. Helper Classes: CombinerProgram, SpecialShaders, Readers
 *===========================================================================*/

static inline u32 correctFirstStageParam(u32 _param) {
	switch (_param) {
	case G_GCI_TEXEL1: return G_GCI_TEXEL0;
	case G_GCI_TEXEL1_ALPHA: return G_GCI_TEXEL0_ALPHA;
	default: return _param;
	}
}

static inline u32 correctFirstStageParam2Cyc(u32 _param) {
	return (_param == G_GCI_COMBINED) ? G_GCI_HALF : _param;
}

static inline u32 correctSecondStageParam(u32 _param) {
	switch (_param) {
	case G_GCI_TEXEL0: return G_GCI_TEXEL1;
	case G_GCI_TEXEL1: return G_GCI_TEXEL0;
	case G_GCI_TEXEL0_ALPHA: return G_GCI_TEXEL1_ALPHA;
	case G_GCI_TEXEL1_ALPHA: return G_GCI_TEXEL0_ALPHA;
	default: return _param;
	}
}

static void correctStageParams(CombinerStage & _stage, u32(*fn)(u32)) {
	for (u32 i = 0; i < _stage.numOps; ++i) {
		_stage.op[i].param1 = fn(_stage.op[i].param1);
		_stage.op[i].param2 = fn(_stage.op[i].param2);
		_stage.op[i].param3 = fn(_stage.op[i].param3);
	}
}

static u32 collectStageInputs(const CombinerStage & _stage) {
	u32 mask = 0;
	for (u32 i = 0; i < _stage.numOps; ++i) {
		mask |= (1u << _stage.op[i].param1);
		if (_stage.op[i].op == INTER) {
			mask |= (1u << _stage.op[i].param2);
			mask |= (1u << _stage.op[i].param3);
		}
	}
	return mask;
}

class MetalCombinerProgram : public graphics::CombinerProgram
{
public:
	MetalCombinerProgram(Combiner & _color, Combiner & _alpha, const CombinerKey & _key)
		: m_key(_key)
		, m_color(_color)
		, m_alpha(_alpha)
		, m_inputs(0)
	{
		const u32 cycleType = m_key.getCycleType();
		if (cycleType != G_CYC_2CYCLE) {
			correctStageParams(m_alpha.stage[0], correctFirstStageParam);
			correctStageParams(m_color.stage[0], correctFirstStageParam);
		} else {
			correctStageParams(m_alpha.stage[0], correctFirstStageParam2Cyc);
			correctStageParams(m_color.stage[0], correctFirstStageParam2Cyc);
			if (m_alpha.numStages == 2)
				correctStageParams(m_alpha.stage[1], correctSecondStageParam);
			if (m_color.numStages == 2)
				correctStageParams(m_color.stage[1], correctSecondStageParam);
		}

		m_inputs |= collectStageInputs(m_alpha.stage[0]);
		m_inputs |= collectStageInputs(m_color.stage[0]);
		if (cycleType == G_CYC_2CYCLE) {
			if (m_alpha.numStages == 2)
				m_inputs |= collectStageInputs(m_alpha.stage[1]);
			if (m_color.numStages == 2)
				m_inputs |= collectStageInputs(m_color.stage[1]);
		}

		if (!m_key.isRectKey() && isHWLightingAllowed() && ((m_inputs & (1u << G_GCI_SHADE)) != 0)) {
			m_inputs |= (1u << G_GCI_HW_LIGHT);
		}

		gDPCombine combine;
		combine.mux = m_key.getMux();
		m_signExtendColorC   = (cycleType == G_CYC_2CYCLE) && (combine.mRGB1 == G_CCMUX_COMBINED);
		m_signExtendAlphaC   = (cycleType == G_CYC_2CYCLE) && (combine.mA1 == G_ACMUX_COMBINED);
		m_signExtendColorABD = (cycleType == G_CYC_2CYCLE) && !m_signExtendColorC &&
			(combine.aRGB1 == G_CCMUX_COMBINED || ((combine.saRGB1 == G_CCMUX_COMBINED || combine.sbRGB1 == G_CCMUX_COMBINED) && combine.mRGB1 != G_CCMUX_0));
		m_signExtendAlphaABD = (cycleType == G_CYC_2CYCLE) && !m_signExtendAlphaC &&
			(combine.aA1 == G_ACMUX_COMBINED || ((combine.saA1 == G_ACMUX_COMBINED || combine.sbA1 == G_ACMUX_COMBINED) && combine.mA1 != G_ACMUX_0));
	}

	void activate() override;
	void update(bool _force) override;

	const CombinerKey & getKey() const override { return m_key; }

	bool usesTexture() const override {
		return (m_inputs & ((1u << G_GCI_TEXEL0) | (1u << G_GCI_TEXEL0_ALPHA) | (1u << G_GCI_TEXEL1) | (1u << G_GCI_TEXEL1_ALPHA))) != 0;
	}
	bool usesTile(u32 _t) const override {
		if (_t == 0)
			return (m_inputs & ((1u << G_GCI_TEXEL0) | (1u << G_GCI_TEXEL0_ALPHA))) != 0;
		return (m_inputs & ((1u << G_GCI_TEXEL1) | (1u << G_GCI_TEXEL1_ALPHA))) != 0;
	}
	bool usesShade() const override {
		return (m_inputs & ((1u << G_GCI_SHADE) | (1u << G_GCI_SHADE_ALPHA))) != 0;
	}
	bool usesLOD() const override {
		return (m_inputs & (1u << G_GCI_LOD_FRACTION)) != 0;
	}
	bool usesHwLighting() const override {
		return (m_inputs & (1u << G_GCI_HW_LIGHT)) != 0;
	}
	bool usesNoise() const {
		return (m_inputs & (1u << G_GCI_NOISE)) != 0;
	}

	bool getBinaryForm(std::vector<char> & /*_buffer*/) override { return false; }

	const Combiner & getColorCombiner() const { return m_color; }
	const Combiner & getAlphaCombiner() const { return m_alpha; }
	bool signExtendColorC() const { return m_signExtendColorC; }
	bool signExtendColorABD() const { return m_signExtendColorABD; }
	bool signExtendAlphaC() const { return m_signExtendAlphaC; }
	bool signExtendAlphaABD() const { return m_signExtendAlphaABD; }

private:
	CombinerKey m_key;
	Combiner m_color;
	Combiner m_alpha;
	u32 m_inputs;
	bool m_signExtendColorC = false;
	bool m_signExtendColorABD = false;
	bool m_signExtendAlphaC = false;
	bool m_signExtendAlphaABD = false;
};

class MetalSpecialShader : public graphics::ShaderProgram
{
public:
	explicit MetalSpecialShader(MetalShaderMode _mode) : m_mode(_mode) {}
	void activate() override;
	void update(bool _force) override { if (_force) activate(); }
	const CombinerKey & getKey() const override { return CombinerKey::getEmpty(); }
	bool usesTexture() const override { return true; }
	bool usesTile(u32 _t) const override { return _t == 0; }
	bool usesShade() const override { return false; }
	bool usesLOD() const override { return false; }
	bool usesHwLighting() const override { return false; }
	bool getBinaryForm(std::vector<char> &) override { return false; }
	MetalShaderMode getMode() const { return m_mode; }
private:
	MetalShaderMode m_mode;
};

class MetalTexrectDrawerShader : public graphics::TexrectDrawerShaderProgram
{
public:
	void activate() override;
	void update(bool _force) override { if (_force) activate(); }
	const CombinerKey & getKey() const override { return CombinerKey::getEmpty(); }
	bool usesTexture() const override { return true; }
	bool usesTile(u32 _t) const override { return _t == 0; }
	bool usesShade() const override { return false; }
	bool usesLOD() const override { return false; }
	bool usesHwLighting() const override { return false; }
	bool getBinaryForm(std::vector<char> &) override { return false; }
	void setTextureSize(u32 _width, u32 _height) override;
	void setEnableAlphaTest(int _enable) override;
};

class MetalTextDrawerShader : public graphics::TextDrawerShaderProgram
{
public:
	void activate() override;
	void update(bool _force) override { if (_force) activate(); }
	const CombinerKey & getKey() const override { return CombinerKey::getEmpty(); }
	bool usesTexture() const override { return true; }
	bool usesTile(u32 _t) const override { return _t == 0; }
	bool usesShade() const override { return false; }
	bool usesLOD() const override { return false; }
	bool usesHwLighting() const override { return false; }
	bool getBinaryForm(std::vector<char> &) override { return false; }
	void setTextColor(float * _color) override;
};

class MetalPixelReadBuffer : public graphics::PixelReadBuffer
{
public:
	explicit MetalPixelReadBuffer(size_t _size) : m_data(_size, 0) {}
	void readPixels(s32 _x, s32 _y, u32 _width, u32 _height, graphics::Parameter _format, graphics::Parameter _type) override
	{
		if (ContextImpl::current() == nullptr)
			return;
		graphics::ObjectHandle readFBO = ContextImpl::current()->getReadFramebuffer();
		graphics::ObjectHandle texHandle = (_format == graphics::colorFormat::DEPTH)
			? ContextImpl::current()->getFramebufferDepthTexture(readFBO)
			: ContextImpl::current()->getFramebufferColorTexture(readFBO);
		ContextImpl::current()->readTexturePixels(texHandle, _x, _y, _width, _height, _format, _type, m_data.data(), m_data.size(), true);
	}
	void * getDataRange(u32 _offset, u32 /*_range*/) override
	{
		if (_offset >= m_data.size()) return nullptr;
		return m_data.data() + _offset;
	}
	void closeReadBuffer() override {}
	void bind() override {}
	void unbind() override {}
private:
	std::vector<u8> m_data;
};

class MetalColorBufferReader : public graphics::ColorBufferReader
{
public:
	explicit MetalColorBufferReader(CachedTexture * _pTexture)
		: graphics::ColorBufferReader(_pTexture)
	{
	}
	void cleanUp() override {}
private:
	const u8 * _readPixels(const ReadColorBufferParams& _params, u32& _heightOffset, u32& _stride) override
	{
		if (ContextImpl::current() == nullptr)
			return nullptr;
		graphics::ObjectHandle readFBO = ContextImpl::current()->getReadFramebuffer();
		graphics::ObjectHandle texHandle = ContextImpl::current()->getFramebufferColorTexture(readFBO);
		if (!texHandle.isNotNull() && m_pTexture != nullptr)
			texHandle = m_pTexture->name;
		const size_t rowBytes = static_cast<size_t>(m_pTexture->width) * _params.colorFormatBytes;
		const size_t totalBytes = rowBytes * (_params.y0 + _params.height);
		if (m_readBuf.size() < totalBytes)
			m_readBuf.resize(totalBytes);
		if (!ContextImpl::current()->readTexturePixels(texHandle, _params.x0, _params.y0, m_pTexture->width, _params.height,
													   _params.colorFormat, _params.colorType, m_readBuf.data(), m_readBuf.size(), _params.sync)) {
			return nullptr;
		}
		_heightOffset = 0;
		_stride = m_pTexture->width;
		return m_readBuf.data();
	}
	std::vector<u8> m_readBuf;
};

/*===========================================================================
 * 5. Metal ContextImpl State & Implementation
 *===========================================================================*/

struct MetalTexObj {
	id<MTLTexture> texture = nil;
	u32 width = 0;
	u32 height = 0;
	MTLPixelFormat pixelFormat = MTLPixelFormatRGBA8Unorm;
	graphics::TextureParam minFilter = graphics::textureParameters::FILTER_NEAREST;
	graphics::TextureParam magFilter = graphics::textureParameters::FILTER_NEAREST;
	graphics::TextureParam wrapS = graphics::textureParameters::WRAP_REPEAT;
	graphics::TextureParam wrapT = graphics::textureParameters::WRAP_REPEAT;
	bool needsClear = false;
};

struct MetalFBO {
	graphics::ObjectHandle colorTex;
	graphics::ObjectHandle depthTex;
	bool isRenderbufferDepth = false;
};

struct PipelineKey {
	u32 colorFormat;
	u32 depthFormat;
	bool blendEnabled;
	u32 srcRGB;
	u32 dstRGB;
	u32 srcA;
	u32 dstA;
	bool writesDepth;

	bool operator==(const PipelineKey & o) const {
		return colorFormat == o.colorFormat &&
			   depthFormat == o.depthFormat &&
			   blendEnabled == o.blendEnabled &&
			   srcRGB == o.srcRGB &&
			   dstRGB == o.dstRGB &&
			   srcA == o.srcA &&
			   dstA == o.dstA &&
			   writesDepth == o.writesDepth;
	}
};

struct PipelineKeyHash {
	size_t operator()(const PipelineKey & k) const {
		size_t h = k.colorFormat;
		h = h * 31 + k.depthFormat;
		h = h * 31 + (k.blendEnabled ? 1 : 0);
		h = h * 31 + k.srcRGB;
		h = h * 31 + k.dstRGB;
		h = h * 31 + k.srcA;
		h = h * 31 + k.dstA;
		h = h * 31 + (k.writesDepth ? 1 : 0);
		return h;
	}
};

struct MetalBackendState {
	id<MTLDevice> device = nil;
	id<MTLCommandQueue> commandQueue = nil;
	id<MTLLibrary> shaderLibrary = nil;
	id<MTLFunction> vertFunc = nil;
	id<MTLFunction> fragColorFunc = nil;
	id<MTLFunction> fragDepthFunc = nil;
	id<MTLRenderPipelineState> presentPSO = nil;
	id<MTLSamplerState> presentSampler = nil;

	id<MTLCommandBuffer> cmdBuffer = nil;
	id<MTLRenderCommandEncoder> renderEncoder = nil;
	graphics::ObjectHandle activeEncoderFBO = graphics::ObjectHandle(0xFFFFFFFFu);

	u32 nextTexId = 1;
	u32 nextFBOId = 1;
	u32 nextRBOId = 0x80000001u;

	std::unordered_map<u32, MetalTexObj> textures;
	std::unordered_map<u32, MetalFBO> fbos;
	std::unordered_map<PipelineKey, id<MTLRenderPipelineState>, PipelineKeyHash> pipelines;
	std::unordered_map<u32, id<MTLSamplerState>> samplers;
	std::unordered_map<u32, id<MTLDepthStencilState>> depthStates;

	id<MTLTexture> dummyFloatTex = nil;
	id<MTLTexture> dummyUintTex = nil;

	graphics::ObjectHandle drawFBO = graphics::ObjectHandle::defaultFramebuffer;
	graphics::ObjectHandle readFBO = graphics::ObjectHandle::defaultFramebuffer;
	graphics::ObjectHandle boundTex[8];

	graphics::ClampMode clampMode = graphics::ClampMode::ClippingEnabled;
	bool blendEnabled = false;
	bool cullFaceEnabled = false;
	bool depthTestEnabled = false;
	bool polygonOffsetEnabled = false;
	bool scissorEnabled = false;

	graphics::CullModeParam cullMode = graphics::cullMode::BACK;
	bool depthWriteEnabled = false;
	graphics::CompareParam depthCompare = graphics::compare::ALWAYS;

	s32 vpX = 0, vpY = 0, vpW = 640, vpH = 480;
	s32 scX = 0, scY = 0, scW = 640, scH = 480;

	graphics::BlendParam srcBlendRGB = graphics::blend::ONE;
	graphics::BlendParam dstBlendRGB = graphics::blend::ZERO;
	graphics::BlendParam srcBlendA = graphics::blend::ONE;
	graphics::BlendParam dstBlendA = graphics::blend::ZERO;
	f32 blendColor[4] = { 0.0f, 0.0f, 0.0f, 0.0f };
	f32 polyFactor = 0.0f, polyUnits = 0.0f;
	s32 unpackAlignment = 4;

	MetalShaderMode shaderMode = MetalShaderMode::Combiner;
	MetalCombinerProgram * activeCombiner = nullptr;
	MetalUniforms uniforms;
	u32 combinerOptionsBits = 0;

	void ensureCommandBuffer() {
		if (cmdBuffer == nil && commandQueue != nil) {
			cmdBuffer = [commandQueue commandBuffer];
		}
	}

	void endRenderEncoder() {
		if (renderEncoder != nil) {
			[renderEncoder endEncoding];
			renderEncoder = nil;
			activeEncoderFBO = graphics::ObjectHandle(0xFFFFFFFFu);
		}
	}

	void flushAndWait() {
		endRenderEncoder();
		if (cmdBuffer != nil) {
			[cmdBuffer commit];
			[cmdBuffer waitUntilCompleted];
			cmdBuffer = nil;
		}
	}

	id<MTLSamplerState> getSampler(const MetalTexObj & obj) {
		u32 key = (u32(obj.minFilter) & 0xF) | ((u32(obj.magFilter) & 0xF) << 4) |
				  ((u32(obj.wrapS) & 0xF) << 8) | ((u32(obj.wrapT) & 0xF) << 12);
		auto it = samplers.find(key);
		if (it != samplers.end())
			return it->second;

		MTLSamplerDescriptor * desc = [[MTLSamplerDescriptor alloc] init];
		desc.minFilter = (obj.minFilter == graphics::textureParameters::FILTER_LINEAR ||
						  obj.minFilter == graphics::textureParameters::FILTER_LINEAR_MIPMAP_NEAREST)
			? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
		desc.magFilter = (obj.magFilter == graphics::textureParameters::FILTER_LINEAR ||
						  obj.magFilter == graphics::textureParameters::FILTER_LINEAR_MIPMAP_NEAREST)
			? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
		desc.mipFilter = MTLSamplerMipFilterNearest;

		auto toAddr = [](graphics::TextureParam p) -> MTLSamplerAddressMode {
			if (p == graphics::textureParameters::WRAP_CLAMP_TO_EDGE)
				return MTLSamplerAddressModeClampToEdge;
			if (p == graphics::textureParameters::WRAP_MIRRORED_REPEAT)
				return MTLSamplerAddressModeMirrorRepeat;
			return MTLSamplerAddressModeRepeat;
		};
		desc.sAddressMode = toAddr(obj.wrapS);
		desc.tAddressMode = toAddr(obj.wrapT);
		id<MTLSamplerState> s = [device newSamplerStateWithDescriptor:desc];
		samplers[key] = s;
		return s;
	}

	id<MTLDepthStencilState> getDepthState(bool hasDepthAttachment, bool forceShaderDepthWrite) {
		bool testEn = hasDepthAttachment && (depthTestEnabled || forceShaderDepthWrite);
		bool writeEn = hasDepthAttachment && (depthWriteEnabled || forceShaderDepthWrite);
		u32 cmp = testEn ? (forceShaderDepthWrite ? u32(graphics::compare::ALWAYS) : u32(depthCompare)) : u32(graphics::compare::ALWAYS);
		u32 key = (testEn ? 1u : 0u) | (writeEn ? 2u : 0u) | (cmp << 2);
		auto it = depthStates.find(key);
		if (it != depthStates.end())
			return it->second;

		MTLDepthStencilDescriptor * desc = [[MTLDepthStencilDescriptor alloc] init];
		desc.depthWriteEnabled = writeEn ? YES : NO;
		MTLCompareFunction mtlCmp = MTLCompareFunctionAlways;
		if (testEn) {
			if (cmp == u32(graphics::compare::ALWAYS))
				mtlCmp = MTLCompareFunctionAlways;
			else if (cmp == u32(graphics::compare::LESS))
				mtlCmp = MTLCompareFunctionLess;
			else
				mtlCmp = MTLCompareFunctionLessEqual;
		}
		desc.depthCompareFunction = mtlCmp;
		id<MTLDepthStencilState> ds = [device newDepthStencilStateWithDescriptor:desc];
		depthStates[key] = ds;
		return ds;
	}

	static MTLBlendFactor toMTLBlendFactor(u32 f) {
		using namespace graphics::blend;
		if (f == u32(ZERO) || f == 0) return MTLBlendFactorZero;
		if (f == u32(ONE) || f == 1) return MTLBlendFactorOne;
		if (f == 0x0300/*GL_SRC_COLOR*/) return MTLBlendFactorSourceColor;
		if (f == 0x0306/*GL_DST_COLOR*/) return MTLBlendFactorDestinationColor;
		if (f == 0x0301/*GL_ONE_MINUS_SRC_COLOR*/) return MTLBlendFactorOneMinusSourceColor;
		if (f == u32(SRC_ALPHA) || f == 0x0302/*GL_SRC_ALPHA*/) return MTLBlendFactorSourceAlpha;
		if (f == u32(ONE_MINUS_SRC_ALPHA) || f == 0x0303/*GL_ONE_MINUS_SRC_ALPHA*/) return MTLBlendFactorOneMinusSourceAlpha;
		if (f == u32(DST_ALPHA) || f == 0x0304/*GL_DST_ALPHA*/) return MTLBlendFactorDestinationAlpha;
		if (f == 0x0305/*GL_ONE_MINUS_DST_ALPHA*/) return MTLBlendFactorOneMinusDestinationAlpha;
		if (f == u32(CONSTANT_ALPHA) || f == 0x8003/*GL_CONSTANT_ALPHA*/) return MTLBlendFactorBlendAlpha;
		if (f == u32(ONE_MINUS_CONSTANT_ALPHA) || f == 0x8004/*GL_ONE_MINUS_CONSTANT_ALPHA*/) return MTLBlendFactorOneMinusBlendAlpha;
		if (f == u32(SRC1_COLOR) || f == 0x88F9/*GL_SRC1_COLOR*/) return MTLBlendFactorSource1Color;
		if (f == u32(ONE_MINUS_SRC1_COLOR) || f == 0x88FA/*GL_ONE_MINUS_SRC1_COLOR*/) return MTLBlendFactorOneMinusSource1Color;
		if (f == u32(SRC1_ALPHA) || f == 0x8589/*GL_SRC1_ALPHA*/) return MTLBlendFactorSource1Alpha;
		if (f == u32(ONE_MINUS_SRC1_ALPHA) || f == 0x88FB/*GL_ONE_MINUS_SRC1_ALPHA*/) return MTLBlendFactorOneMinusSource1Alpha;
		return MTLBlendFactorOne;
	}

	id<MTLRenderPipelineState> getPipeline(MTLPixelFormat colorFmt, MTLPixelFormat depthFmt, bool writesDepth) {
		PipelineKey key{};
		key.colorFormat = u32(colorFmt);
		key.depthFormat = u32(depthFmt);
		key.blendEnabled = blendEnabled;
		key.srcRGB = u32(srcBlendRGB);
		key.dstRGB = u32(dstBlendRGB);
		key.srcA = u32(srcBlendA);
		key.dstA = u32(dstBlendA);
		key.writesDepth = writesDepth && (depthFmt != MTLPixelFormatInvalid);

		auto it = pipelines.find(key);
		if (it != pipelines.end())
			return it->second;

		MTLRenderPipelineDescriptor * desc = [[MTLRenderPipelineDescriptor alloc] init];
		desc.vertexFunction = vertFunc;
		desc.fragmentFunction = key.writesDepth ? fragDepthFunc : fragColorFunc;
		desc.colorAttachments[0].pixelFormat = colorFmt;
		if (blendEnabled) {
			desc.colorAttachments[0].blendingEnabled = YES;
			desc.colorAttachments[0].sourceRGBBlendFactor = toMTLBlendFactor(key.srcRGB);
			desc.colorAttachments[0].destinationRGBBlendFactor = toMTLBlendFactor(key.dstRGB);
			desc.colorAttachments[0].sourceAlphaBlendFactor = toMTLBlendFactor(key.srcA);
			desc.colorAttachments[0].destinationAlphaBlendFactor = toMTLBlendFactor(key.dstA);
		} else {
			desc.colorAttachments[0].blendingEnabled = NO;
		}
		desc.depthAttachmentPixelFormat = depthFmt;

		NSError * err = nil;
		id<MTLRenderPipelineState> pso = [device newRenderPipelineStateWithDescriptor:desc error:&err];
		pipelines[key] = pso;
		return pso;
	}

	id<MTLRenderCommandEncoder> ensureRenderEncoder(bool clearColor = false, const float * clearRGBA = nullptr,
													bool clearDepth = false)
	{
		ensureCommandBuffer();
		if (cmdBuffer == nil) return nil;

		u32 fboId = u32(drawFBO);
		auto fboIt = fbos.find(fboId);
		if (fboIt == fbos.end()) return nil;
		const MetalFBO & fbo = fboIt->second;

		auto colIt = textures.find(u32(fbo.colorTex));
		if (colIt == textures.end() || colIt->second.texture == nil) return nil;
		id<MTLTexture> colTex = colIt->second.texture;

		id<MTLTexture> depTex = nil;
		auto depIt = textures.end();
		if (fbo.depthTex.isNotNull()) {
			depIt = textures.find(u32(fbo.depthTex));
			if (depIt != textures.end() && depIt->second.texture != nil &&
				depIt->second.width == colIt->second.width && depIt->second.height == colIt->second.height) {
				depTex = depIt->second.texture;
			}
		}

		if (renderEncoder != nil && activeEncoderFBO == drawFBO && !clearColor && !clearDepth) {
			return renderEncoder;
		}

		endRenderEncoder();

		MTLRenderPassDescriptor * rpd = [MTLRenderPassDescriptor renderPassDescriptor];
		rpd.colorAttachments[0].texture = colTex;
		if (clearColor && clearRGBA != nullptr) {
			rpd.colorAttachments[0].loadAction = MTLLoadActionClear;
			rpd.colorAttachments[0].clearColor = MTLClearColorMake(clearRGBA[0], clearRGBA[1], clearRGBA[2], clearRGBA[3]);
		} else {
			rpd.colorAttachments[0].loadAction = MTLLoadActionLoad;
		}
		rpd.colorAttachments[0].storeAction = MTLStoreActionStore;

		if (depTex != nil) {
			rpd.depthAttachment.texture = depTex;
			bool doClearDepth = clearDepth;
			if (depIt != textures.end() && depIt->second.needsClear) {
				doClearDepth = true;
				depIt->second.needsClear = false;
			}
			if (doClearDepth) {
				rpd.depthAttachment.loadAction = MTLLoadActionClear;
				rpd.depthAttachment.clearDepth = 1.0;
			} else {
				rpd.depthAttachment.loadAction = MTLLoadActionLoad;
			}
			rpd.depthAttachment.storeAction = MTLStoreActionStore;
		}

		renderEncoder = [cmdBuffer renderCommandEncoderWithDescriptor:rpd];
		activeEncoderFBO = drawFBO;
		return renderEncoder;
	}

	void clearDepthTexture(id<MTLTexture> depthTex) {
		if (depthTex == nil) return;
		endRenderEncoder();
		ensureCommandBuffer();
		if (cmdBuffer == nil) return;
		MTLRenderPassDescriptor * rpd = [MTLRenderPassDescriptor renderPassDescriptor];
		rpd.depthAttachment.texture = depthTex;
		rpd.depthAttachment.loadAction = MTLLoadActionClear;
		rpd.depthAttachment.clearDepth = 1.0;
		rpd.depthAttachment.storeAction = MTLStoreActionStore;
		id<MTLRenderCommandEncoder> enc = [cmdBuffer renderCommandEncoderWithDescriptor:rpd];
		[enc endEncoding];
	}
};

static MetalBackendState * g_metal = nullptr;
static ContextImpl * g_contextInstance = nullptr;

/*---------------Shader Callbacks-------------*/

void MetalCombinerProgram::activate()
{
	if (g_metal == nullptr) return;
	g_metal->shaderMode = MetalShaderMode::Combiner;
	g_metal->activeCombiner = this;
}

void MetalCombinerProgram::update(bool /*_force*/)
{
	if (g_metal == nullptr) return;
	g_metal->shaderMode = MetalShaderMode::Combiner;
	g_metal->activeCombiner = this;
	if (usesNoise() || ((gDP.otherMode.cycleType < G_CYC_COPY) &&
		(gDP.otherMode.colorDither == G_CD_NOISE || gDP.otherMode.alphaDither == G_AD_NOISE || gDP.otherMode.alphaCompare == G_AC_DITHER))) {
		g_noiseTexture.update();
	}
}

void MetalSpecialShader::activate()
{
	if (g_metal == nullptr) return;
	g_metal->shaderMode = m_mode;
	if (m_mode == MetalShaderMode::DepthFog) {
		g_metal->srcBlendRGB = graphics::blend::SRC_ALPHA;
		g_metal->dstBlendRGB = graphics::blend::ONE_MINUS_SRC_ALPHA;
		g_metal->srcBlendA = graphics::blend::SRC_ALPHA;
		g_metal->dstBlendA = graphics::blend::ONE_MINUS_SRC_ALPHA;
		g_paletteTexture.update();
	}
	gDP.changed |= CHANGED_COMBINE;
}

void MetalTexrectDrawerShader::activate()
{
	if (g_metal == nullptr) return;
	g_metal->shaderMode = MetalShaderMode::TexrectDrawerDraw;
	g_metal->uniforms.uPrimDepth = (gDP.otherMode.depthSource == G_ZS_PRIM) ? gDP.primDepth.z : 0.0f;
	gDP.changed |= CHANGED_COMBINE;
}

void MetalTexrectDrawerShader::setTextureSize(u32 _width, u32 _height)
{
	if (g_metal == nullptr) return;
	g_metal->uniforms.uSpecialTexSize[0] = float(_width);
	g_metal->uniforms.uSpecialTexSize[1] = float(_height);
	gDP.changed |= CHANGED_COMBINE;
}

void MetalTexrectDrawerShader::setEnableAlphaTest(int _enable)
{
	if (g_metal == nullptr) return;
	g_metal->uniforms.uEnableAlphaTest = _enable;
	gDP.changed |= CHANGED_COMBINE;
}

void MetalTextDrawerShader::activate()
{
	if (g_metal == nullptr) return;
	g_metal->shaderMode = MetalShaderMode::TextDrawer;
	gDP.changed |= CHANGED_COMBINE;
}

void MetalTextDrawerShader::setTextColor(float * _color)
{
	if (g_metal == nullptr || _color == nullptr) return;
	memcpy(g_metal->uniforms.uTextColor, _color, sizeof(float) * 4);
}

/*---------------Uniform Sync before Draw-------------*/

static void syncMetalUniforms(bool _isRect, const graphics::CombinerProgram * _combinerParam)
{
	if (g_metal == nullptr) return;
	MetalUniforms & u = g_metal->uniforms;

	if (_combinerParam != nullptr) {
		const MetalCombinerProgram * mcp = dynamic_cast<const MetalCombinerProgram*>(_combinerParam);
		if (mcp != nullptr) {
			g_metal->shaderMode = MetalShaderMode::Combiner;
			g_metal->activeCombiner = const_cast<MetalCombinerProgram*>(mcp);
		} else {
			const MetalSpecialShader * msp = dynamic_cast<const MetalSpecialShader*>(_combinerParam);
			if (msp != nullptr) {
				g_metal->shaderMode = msp->getMode();
			}
		}
	}

	u.uIsRect = _isRect ? 1 : 0;
	u.uFlipY = (g_metal->drawFBO != graphics::ObjectHandle::defaultFramebuffer) ? 1 : 0;
	u.uShaderMode = int32_t(g_metal->shaderMode);
	u.uClipRatio = float(gSP.clipRatio);
	u.uScreenSpaceTriangle = (dwnd().getDrawer().getDrawingState() == DrawingState::ScreenSpaceTriangle) ? 1 : 0;
	u.uBilinearMode = config.texture.bilinearMode;
	u.uEnableLegacyBlending = 1;
	config.generalEmulation.enableFragmentDepthWrite = 0;
	u.uEnableFragmentDepthWrite = 0;
	u.uGammaCorrectionLevel = (config.gammaCorrection.force != 0) ? config.gammaCorrection.level : 2.0f;

	f32 scaleX = 1.0f / 640.0f, scaleY = 1.0f / 480.0f;
	calcCoordsScales(frameBufferList().getCurrent(), scaleX, scaleY);
	u.uScreenCoordsScale[0] = 2.0f * scaleX;
	u.uScreenCoordsScale[1] = -2.0f * scaleY;

	if (RSP.LLE) {
		u.uDepthScale[0] = 0.5f;
		u.uDepthScale[1] = 0.5f;
		u.uFogUsage = 0;
	} else {
		u.uDepthScale[0] = gSP.viewport.vscale[2];
		u.uDepthScale[1] = gSP.viewport.vtrans[2];
		int nFogUsage = ((gSP.geometryMode & G_FOG) != 0) ? 1 : 0;
		if (GBI.getMicrocodeType() == F3DAM) {
			const s16 fogMode = ((gSP.geometryMode >> 13) & 9) + 0xFFF8;
			if (fogMode == 0) nFogUsage = 1;
			else if (fogMode > 0) nFogUsage = 2;
		}
		u.uFogUsage = nFogUsage;
		u.uFogScale[0] = gSP.fog.multiplierf;
		u.uFogScale[1] = gSP.fog.offsetf;
	}

	if (dwnd().getDrawer().isTexrectDrawerMode()) {
		u.uScreenScale[0] = 1.0f;
		u.uScreenScale[1] = 1.0f;
	} else {
		FrameBuffer * pBuffer = frameBufferList().getCurrent();
		if (pBuffer == nullptr) {
			u.uScreenScale[0] = dwnd().getScaleX();
			u.uScreenScale[1] = dwnd().getScaleY();
		} else {
			u.uScreenScale[0] = pBuffer->m_scale;
			u.uScreenScale[1] = pBuffer->m_scale;
		}
	}

	memcpy(u.uRectColor, &gDP.rectColor.r, sizeof(float) * 4);
	memcpy(u.uFogColor, &gDP.fogColor.r, sizeof(float) * 4);
	memcpy(u.uCenterColor, &gDP.key.center.r, sizeof(float) * 4);
	memcpy(u.uScaleColor, &gDP.key.scale.r, sizeof(float) * 4);
	memcpy(u.uBlendColor, &gDP.blendColor.r, sizeof(float) * 4);
	memcpy(u.uEnvColor, &gDP.envColor.r, sizeof(float) * 4);
	memcpy(u.uPrimColor, &gDP.primColor.r, sizeof(float) * 4);
	u.uPrimLod = gDP.primColor.l;
	u.uK4 = _FIXED2FLOATCOLOR(gDP.convert.k4, 8);
	u.uK5 = _FIXED2FLOATCOLOR(gDP.convert.k5, 8);

	u.uDepthSource = gDP.otherMode.depthSource;
	if (gDP.otherMode.depthSource == G_ZS_PRIM)
		u.uPrimDepth = gDP.primDepth.z;

	int renderTarget = 0;
	if (isCurrentColorImageDepthImage()) {
		renderTarget = isDepthCompareEnabled() ? 2 : 1;
	}
	u.uRenderTarget = renderTarget;

	MetalCombinerProgram * cmb = g_metal->activeCombiner;
	if (cmb == nullptr || g_metal->shaderMode != MetalShaderMode::Combiner)
		return;

	const CombinerKey & key = cmb->getKey();
	u.uCycleType = int32_t(key.getCycleType());
	u.uBilerp[0] = (key.getBilerp() & 2) != 0 ? 1 : 0;
	u.uBilerp[1] = (key.getBilerp() & 1) != 0 ? 1 : 0;

	u.uUsesTexture = cmb->usesTexture() ? 1 : 0;
	u.uUsesTile0 = cmb->usesTile(0) ? 1 : 0;
	u.uUsesTile1 = cmb->usesTile(1) ? 1 : 0;
	u.uUsesLOD = cmb->usesLOD() ? 1 : 0;
	u.uUsesHwLighting = cmb->usesHwLighting() ? 1 : 0;

	u.uSignExtendColorC = cmb->signExtendColorC() ? 1 : 0;
	u.uSignExtendColorABD = cmb->signExtendColorABD() ? 1 : 0;
	u.uSignExtendAlphaC = cmb->signExtendAlphaC() ? 1 : 0;
	u.uSignExtendAlphaABD = cmb->signExtendAlphaABD() ? 1 : 0;

	const Combiner & colCmb = cmb->getColorCombiner();
	const Combiner & alpCmb = cmb->getAlphaCombiner();
	u.uNumColorStages = int32_t(colCmb.numStages);
	u.uNumAlphaStages = int32_t(alpCmb.numStages);
	for (u32 s = 0; s < 2; ++s) {
		u.colorStages[s].numOps = int32_t(colCmb.stage[s].numOps);
		for (u32 i = 0; i < 6; ++i) {
			u.colorStages[s].ops[i].op = int32_t(colCmb.stage[s].op[i].op);
			u.colorStages[s].ops[i].param1 = int32_t(colCmb.stage[s].op[i].param1);
			u.colorStages[s].ops[i].param2 = int32_t(colCmb.stage[s].op[i].param2);
			u.colorStages[s].ops[i].param3 = int32_t(colCmb.stage[s].op[i].param3);
		}
		u.alphaStages[s].numOps = int32_t(alpCmb.stage[s].numOps);
		for (u32 i = 0; i < 6; ++i) {
			u.alphaStages[s].ops[i].op = int32_t(alpCmb.stage[s].op[i].op);
			u.alphaStages[s].ops[i].param1 = int32_t(alpCmb.stage[s].op[i].param1);
			u.alphaStages[s].ops[i].param2 = int32_t(alpCmb.stage[s].op[i].param2);
			u.alphaStages[s].ops[i].param3 = int32_t(alpCmb.stage[s].op[i].param3);
		}
	}

	if (gDP.otherMode.cycleType == G_CYC_FILL) {
		u.uEnableAlphaTest = 0;
		u.uAlphaCvgSel = 0;
	} else if (gDP.otherMode.cycleType == G_CYC_COPY) {
		u.uAlphaCvgSel = 0;
		if (gDP.otherMode.alphaCompare & G_AC_THRESHOLD) {
			u.uEnableAlphaTest = 1;
			u.uAlphaTestValue = 0.5f;
		} else {
			u.uEnableAlphaTest = 0;
		}
	} else if ((gDP.otherMode.alphaCompare & G_AC_THRESHOLD) != 0) {
		u.uEnableAlphaTest = 1;
		u.uAlphaTestValue = gDP.blendColor.a;
		u.uAlphaCvgSel = gDP.otherMode.alphaCvgSel;
	} else {
		u.uEnableAlphaTest = 0;
		u.uAlphaCvgSel = gDP.otherMode.alphaCvgSel;
	}
	u.uCvgXAlpha = gDP.otherMode.cvgXAlpha;

	if (gDP.otherMode.cycleType < G_CYC_COPY) {
		u.uAlphaCompareMode = gDP.otherMode.alphaCompare;
		u.uAlphaDitherMode = gDP.otherMode.alphaDither;
		u.uColorDitherMode = gDP.otherMode.colorDither;
	} else {
		u.uAlphaCompareMode = 0;
		u.uAlphaDitherMode = 0;
		u.uColorDitherMode = 0;
	}

	u.uCvgDest = gDP.otherMode.cvgDest;
	u.uBlendAlphaMode = dwnd().getDrawer().isTexrectDrawerMode() ? 2 : gDP.otherMode.forceBlender;

	u.uBlendMux1[0] = gDP.otherMode.c1_m1a;
	u.uBlendMux1[1] = gDP.otherMode.c1_m1b;
	u.uBlendMux1[2] = gDP.otherMode.c1_m2a;
	u.uBlendMux1[3] = gDP.otherMode.c1_m2b;
	u.uBlendMux2[0] = gDP.otherMode.c2_m1a;
	u.uBlendMux2[1] = gDP.otherMode.c2_m1b;
	u.uBlendMux2[2] = gDP.otherMode.c2_m2a;
	u.uBlendMux2[3] = gDP.otherMode.c2_m2b;

	if (u.uCycleType == G_CYC_1CYCLE) {
		u.uForceBlendCycle1 = gDP.otherMode.forceBlender;
	} else if (u.uCycleType == G_CYC_2CYCLE) {
		u.uForceBlendCycle1 = 1;
		u.uForceBlendCycle2 = gDP.otherMode.forceBlender;
		const u32 mode = _SHIFTR(gDP.otherMode.l, 16, 16);
		if (mode == 0x0040 || mode == 0x0050 || (mode == 0x0150 && (config.generalEmulation.hacks & hack_TonyHawk) != 0)) {
			u.uForceBlendCycle1 = 0;
			u.uForceBlendCycle2 = 0;
		}
	}

	if (cmb->usesTexture()) {
		u.uTexturePersp = (RSP.LLE || GBI.isTexturePersp()) ? gDP.otherMode.texturePersp : 1;
		u.uTextureFilterMode = gDP.otherMode.textureFilter;
		if (gSP.textureTile[0] != nullptr) u.uTextureFormat[0] = gSP.textureTile[0]->format;
		if (gSP.textureTile[1] != nullptr) u.uTextureFormat[1] = gSP.textureTile[1]->format;
		u.uTextureConvert = gDP.otherMode.convert_one;
		u.uConvertParams[0] = gDP.convert.k0;
		u.uConvertParams[1] = gDP.convert.k1;
		u.uConvertParams[2] = gDP.convert.k2;
		u.uConvertParams[3] = gDP.convert.k3;

		u.uMinLod = gDP.primColor.m;
		u.uMaxTile = gSP.texture.level;
		u.uEnableLod = (gDP.otherMode.textureLOD == G_TL_LOD) ? 1 : 0;
		u.uTextureDetail = gDP.otherMode.textureDetail;

		TextureCache & cache = textureCache();
		int nFbMonochromeMode0 = 0, nFbMonochromeMode1 = 0;
		int nFbFixedAlpha0 = 0, nFbFixedAlpha1 = 0;
		if (cache.current[0] != nullptr && cache.current[0]->frameBufferTexture != CachedTexture::fbNone) {
			if (cache.current[0]->size == G_IM_SIZ_8b) {
				nFbMonochromeMode0 = 1;
				if (gDP.otherMode.imageRead == 0) nFbFixedAlpha0 = 1;
			} else if (gSP.textureTile[0] != nullptr && gSP.textureTile[0]->size == G_IM_SIZ_16b && gSP.textureTile[0]->format == G_IM_FMT_IA) {
				nFbMonochromeMode0 = 2;
			} else if ((config.generalEmulation.hacks & hack_ZeldaMonochrome) != 0 &&
					   cache.current[0]->size == G_IM_SIZ_16b &&
					   gSP.textureTile[0] != nullptr && gSP.textureTile[0]->size == G_IM_SIZ_8b &&
					   gSP.textureTile[0]->format == G_IM_FMT_CI) {
				nFbMonochromeMode0 = 3;
				nFbMonochromeMode1 = 3;
			}
		}
		if (cache.current[1] != nullptr && cache.current[1]->frameBufferTexture != CachedTexture::fbNone) {
			if (cache.current[1]->size == G_IM_SIZ_8b) {
				nFbMonochromeMode1 = 1;
				if (gDP.otherMode.imageRead == 0) nFbFixedAlpha1 = 1;
			} else if (gSP.textureTile[1] != nullptr && gSP.textureTile[1]->size == G_IM_SIZ_16b && gSP.textureTile[1]->format == G_IM_FMT_IA) {
				nFbMonochromeMode1 = 2;
			}
		}
		u.uFbMonochrome[0] = nFbMonochromeMode0;
		u.uFbMonochrome[1] = nFbMonochromeMode1;
		u.uFbFixedAlpha[0] = nFbFixedAlpha0;
		u.uFbFixedAlpha[1] = nFbFixedAlpha1;

		if (!key.isRectKey()) {
			int nFB[2] = { 0, 0 };
			for (u32 t = 0; t < 2; ++t) {
				if (!cmb->usesTile(t)) continue;
				gDPTile * pTile = gSP.textureTile[t];
				float * pTexOffset = (t == 0) ? u.uTexOffset0 : u.uTexOffset1;
				if (pTile != nullptr) {
					if (pTile->textureMode == TEXTUREMODE_BGIMAGE || pTile->textureMode == TEXTUREMODE_FRAMEBUFFER_BG) {
						pTexOffset[0] = 0.0f;
						pTexOffset[1] = 0.0f;
					} else {
						float fuls = pTile->fuls;
						float fult = pTile->fult;
						if (pTile->frameBufferAddress > 0) {
							FrameBuffer * pBuffer = frameBufferList().getBuffer(pTile->frameBufferAddress);
							if (pBuffer != nullptr) {
								if (pTile->masks > 0 && pTile->clamps == 0)
									fuls = float(pTile->uls % (1 << pTile->masks));
								if (pTile->maskt > 0 && pTile->clampt == 0)
									fult = float(pTile->ult % (1 << pTile->maskt));
							} else {
								pTile->frameBufferAddress = 0;
							}
						}
						pTexOffset[0] = fuls;
						pTexOffset[1] = fult;
					}
				}
				CachedTexture * pTexture = cache.current[t];
				if (pTexture != nullptr) {
					f32 shiftScaleS = 1.0f, shiftScaleT = 1.0f;
					getTextureShiftScale(t, cache, shiftScaleS, shiftScaleT);
					float * pShift = (t == 0) ? u.uCacheShiftScale0 : u.uCacheShiftScale1;
					float * pScale = (t == 0) ? u.uCacheScale0 : u.uCacheScale1;
					float * pOff   = (t == 0) ? u.uCacheOffset0 : u.uCacheOffset1;
					pShift[0] = shiftScaleS; pShift[1] = shiftScaleT;
					pScale[0] = pTexture->hdRatioS; pScale[1] = pTexture->hdRatioT;
					pOff[0]   = pTexture->offsetS;  pOff[1]   = pTexture->offsetT;
					nFB[t] = pTexture->frameBufferTexture;
				}
			}
			u.uCacheFrameBuffer[0] = nFB[0];
			u.uCacheFrameBuffer[1] = nFB[1];
			u.uTexScale[0] = gSP.texture.scales;
			u.uTexScale[1] = gSP.texture.scalet;
		}

		const bool replaceTex1ByTex0 = needReplaceTex1ByTex0();
		for (u32 t = 0; t < 2; ++t) {
			float * pWrap = (t == 0) ? u.uTexWrap0 : u.uTexWrap1;
			float * pClamp = (t == 0) ? u.uTexClamp0 : u.uTexClamp1;
			float * pWrapEn = (t == 0) ? u.uTexWrapEn0 : u.uTexWrapEn1;
			float * pClampEn = (t == 0) ? u.uTexClampEn0 : u.uTexClampEn1;
			float * pMirrorEn = (t == 0) ? u.uTexMirrorEn0 : u.uTexMirrorEn1;
			float * pSize = (t == 0) ? u.uTexSize0 : u.uTexSize1;

			pWrap[0] = pWrap[1] = 1024.0f;
			pClamp[0] = pClamp[1] = 1024.0f;
			pWrapEn[0] = pWrapEn[1] = 0.0f;
			pClampEn[0] = pClampEn[1] = 0.0f;
			pMirrorEn[0] = pMirrorEn[1] = 0.0f;
			pSize[0] = pSize[1] = 1024.0f;

			if (!cmb->usesTile(t)) continue;
			const u32 tile = replaceTex1ByTex0 ? 0 : t;
			const gDPTile * pTile = gSP.textureTile[tile];
			CachedTexture * pTexture = cache.current[tile];
			if (pTile == nullptr || pTexture == nullptr) continue;

			pSize[0] = pTexture->width * pTexture->hdRatioS;
			pSize[1] = pTexture->height * pTexture->hdRatioT;

			if (pTexture->frameBufferTexture != CachedTexture::fbNone) {
				pClamp[0] = f32(pTexture->width) * pTexture->hdRatioS - 1.0f;
				pClamp[1] = f32(pTexture->height) * pTexture->hdRatioT - 1.0f;
				pClampEn[0] = 1.0f;
				pClampEn[1] = 1.0f;
			} else if (pTile->textureMode == TEXTUREMODE_NORMAL && !g_debugger.isDebugMode()) {
				pWrap[0] = f32(1 << pTile->masks) * pTexture->hdRatioS;
				pWrap[1] = f32(1 << pTile->maskt) * pTexture->hdRatioT;
				pClamp[0] = (pTile->flrs - pTile->fuls + 1.0f) * pTexture->hdRatioS - 1.0f;
				pClamp[1] = (pTile->flrt - pTile->fult + 1.0f) * pTexture->hdRatioT - 1.0f;
				pWrapEn[0] = f32(pTile->masks == 0 ? 0 : 1);
				pWrapEn[1] = f32(pTile->maskt == 0 ? 0 : 1);
				pClampEn[0] = f32(gDP.otherMode.cycleType == G_CYC_COPY ? 0 : (pTile->masks == 0 ? 1 : pTile->clamps));
				pClampEn[1] = f32(gDP.otherMode.cycleType == G_CYC_COPY ? 0 : (pTile->maskt == 0 ? 1 : pTile->clampt));
				pMirrorEn[0] = f32(pTile->masks == 0 ? 0 : pTile->mirrors);
				pMirrorEn[1] = f32(pTile->maskt == 0 ? 0 : pTile->mirrort);
			}
		}
	}

	if (cmb->usesHwLighting()) {
		for (u32 i = 0; i <= gSP.numLights && i < 8; ++i) {
			u.uLightDirection[i][0] = gSP.lights.xyz[i][0];
			u.uLightDirection[i][1] = gSP.lights.xyz[i][1];
			u.uLightDirection[i][2] = gSP.lights.xyz[i][2];
			u.uLightDirection[i][3] = 0.0f;
			u.uLightColor[i][0] = gSP.lights.rgb[i][0];
			u.uLightColor[i][1] = gSP.lights.rgb[i][1];
			u.uLightColor[i][2] = gSP.lights.rgb[i][2];
			u.uLightColor[i][3] = 1.0f;
		}
	}
}

/*---------------ContextImpl Methods-------------*/

ContextImpl::ContextImpl()
{
	g_contextInstance = this;
}

ContextImpl::~ContextImpl()
{
	destroy();
	if (g_contextInstance == this)
		g_contextInstance = nullptr;
}

ContextImpl * ContextImpl::current()
{
	return g_contextInstance;
}

void ContextImpl::init()
{
	if (g_metal != nullptr)
		destroy();

	config.generalEmulation.enableFragmentDepthWrite = 0;

	g_metal = new MetalBackendState();
	memset(&g_metal->uniforms, 0, sizeof(MetalUniforms));
	g_metal->uniforms.uClipRatio = 1.0f;
	g_metal->uniforms.uGammaCorrectionLevel = 2.0f;

	id<MTLDevice> dev = (__bridge id<MTLDevice>)Call_VidExt_Metal_GetDevice();
	if (dev == nil) {
		dev = MTLCreateSystemDefaultDevice();
	}
	g_metal->device = dev;
	g_metal->commandQueue = [dev newCommandQueue];

	NSError * err = nil;
	MTLCompileOptions * opts = [[MTLCompileOptions alloc] init];
	opts.fastMathEnabled = YES;
	g_metal->shaderLibrary = [dev newLibraryWithSource:kGLideN64MetalShaderSource options:opts error:&err];
	if (g_metal->shaderLibrary != nil) {
		g_metal->vertFunc = [g_metal->shaderLibrary newFunctionWithName:@"gliden64_vertex"];
		g_metal->fragColorFunc = [g_metal->shaderLibrary newFunctionWithName:@"gliden64_fragment_color"];
		g_metal->fragDepthFunc = [g_metal->shaderLibrary newFunctionWithName:@"gliden64_fragment_depth"];
	}

	// Create 1x1 dummy textures for unbound slots
	{
		MTLTextureDescriptor * td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
																					   width:1
																					  height:1
																				   mipmapped:NO];
		td.usage = MTLTextureUsageShaderRead;
		g_metal->dummyFloatTex = [dev newTextureWithDescriptor:td];
		const u32 zero = 0;
		[g_metal->dummyFloatTex replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&zero bytesPerRow:4];
	}
	{
		MTLTextureDescriptor * td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Uint
																					   width:1
																					  height:1
																				   mipmapped:NO];
		td.usage = MTLTextureUsageShaderRead;
		g_metal->dummyUintTex = [dev newTextureWithDescriptor:td];
		const u32 zero = 0;
		[g_metal->dummyUintTex replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&zero bytesPerRow:4];
	}

	// Create default framebuffer (FBO 0) attachments
	u32 defW = dwnd().getScreenWidth() > 0 ? dwnd().getScreenWidth() : 640;
	u32 defH = dwnd().getScreenHeight() > 0 ? dwnd().getScreenHeight() : 480;
	graphics::ObjectHandle defCol = createTexture(graphics::textureTarget::TEXTURE_2D);
	graphics::Context::InitTextureParams colParams;
	colParams.handle = defCol;
	colParams.width = defW;
	colParams.height = defH;
	colParams.internalFormat = graphics::internalcolorFormat::RGBA8;
	colParams.format = graphics::colorFormat::RGBA;
	colParams.dataType = graphics::datatype::UNSIGNED_BYTE;
	init2DTexture(colParams);

	graphics::ObjectHandle defDep = createTexture(graphics::textureTarget::TEXTURE_2D);
	graphics::Context::InitTextureParams depParams;
	depParams.handle = defDep;
	depParams.width = defW;
	depParams.height = defH;
	depParams.internalFormat = graphics::internalcolorFormat::DEPTH;
	depParams.format = graphics::colorFormat::DEPTH;
	depParams.dataType = graphics::datatype::FLOAT;
	init2DTexture(depParams);

	MetalFBO defFBO;
	defFBO.colorTex = defCol;
	defFBO.depthTex = defDep;
	g_metal->fbos[0] = defFBO;

	// Create presentation pipeline for BGRA8Unorm OpenEmu target texture
	if (g_metal->vertFunc != nil && g_metal->fragColorFunc != nil) {
		MTLRenderPipelineDescriptor * pDesc = [[MTLRenderPipelineDescriptor alloc] init];
		pDesc.vertexFunction = g_metal->vertFunc;
		pDesc.fragmentFunction = g_metal->fragColorFunc;
		pDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
		pDesc.colorAttachments[0].blendingEnabled = NO;
		g_metal->presentPSO = [dev newRenderPipelineStateWithDescriptor:pDesc error:&err];
	}
	{
		MTLSamplerDescriptor * sDesc = [[MTLSamplerDescriptor alloc] init];
		sDesc.minFilter = MTLSamplerMinMagFilterLinear;
		sDesc.magFilter = MTLSamplerMinMagFilterLinear;
		sDesc.sAddressMode = MTLSamplerAddressModeClampToEdge;
		sDesc.tAddressMode = MTLSamplerAddressModeClampToEdge;
		g_metal->presentSampler = [dev newSamplerStateWithDescriptor:sDesc];
	}

	g_metal->combinerOptionsBits = graphics::CombinerProgram::getShaderCombinerOptionsBits();
}

void ContextImpl::destroy()
{
	if (g_metal != nullptr) {
		g_metal->flushAndWait();
		delete g_metal;
		g_metal = nullptr;
	}
}

void ContextImpl::setClampMode(graphics::ClampMode _mode)
{
	if (g_metal != nullptr)
		g_metal->clampMode = _mode;
}

graphics::ClampMode ContextImpl::getClampMode()
{
	return g_metal != nullptr ? g_metal->clampMode : graphics::ClampMode::ClippingEnabled;
}

void ContextImpl::enable(graphics::EnableParam _parameter, bool _enable)
{
	if (g_metal == nullptr) return;
	if (_parameter == graphics::enable::BLEND) g_metal->blendEnabled = _enable;
	else if (_parameter == graphics::enable::CULL_FACE) g_metal->cullFaceEnabled = _enable;
	else if (_parameter == graphics::enable::DEPTH_TEST) g_metal->depthTestEnabled = _enable;
	else if (_parameter == graphics::enable::POLYGON_OFFSET_FILL) g_metal->polygonOffsetEnabled = _enable;
	else if (_parameter == graphics::enable::SCISSOR_TEST) g_metal->scissorEnabled = _enable;
}

u32 ContextImpl::isEnabled(graphics::EnableParam _parameter)
{
	if (g_metal == nullptr) return 0;
	if (_parameter == graphics::enable::BLEND) return g_metal->blendEnabled ? 1 : 0;
	if (_parameter == graphics::enable::CULL_FACE) return g_metal->cullFaceEnabled ? 1 : 0;
	if (_parameter == graphics::enable::DEPTH_TEST) return g_metal->depthTestEnabled ? 1 : 0;
	if (_parameter == graphics::enable::POLYGON_OFFSET_FILL) return g_metal->polygonOffsetEnabled ? 1 : 0;
	if (_parameter == graphics::enable::SCISSOR_TEST) return g_metal->scissorEnabled ? 1 : 0;
	return 0;
}

void ContextImpl::cullFace(graphics::CullModeParam _mode)
{
	if (g_metal != nullptr)
		g_metal->cullMode = _mode;
}

void ContextImpl::enableDepthWrite(bool _enable)
{
	if (g_metal != nullptr)
		g_metal->depthWriteEnabled = _enable;
}

void ContextImpl::setDepthCompare(graphics::CompareParam _mode)
{
	if (g_metal != nullptr)
		g_metal->depthCompare = _mode;
}

void ContextImpl::setViewport(s32 _x, s32 _y, s32 _width, s32 _height)
{
	if (g_metal == nullptr) return;
	g_metal->vpX = _x;
	g_metal->vpY = _y;
	g_metal->vpW = _width;
	g_metal->vpH = _height;
}

void ContextImpl::setScissor(s32 _x, s32 _y, s32 _width, s32 _height)
{
	if (g_metal == nullptr) return;
	g_metal->scX = _x;
	g_metal->scY = _y;
	g_metal->scW = _width;
	g_metal->scH = _height;
}

void ContextImpl::setBlending(graphics::BlendParam _sfactor, graphics::BlendParam _dfactor)
{
	if (g_metal == nullptr) return;
	g_metal->srcBlendRGB = _sfactor;
	g_metal->dstBlendRGB = _dfactor;
	g_metal->srcBlendA = _sfactor;
	g_metal->dstBlendA = _dfactor;
}

void ContextImpl::setBlendingSeparate(graphics::BlendParam _sfactorcolor,
									  graphics::BlendParam _dfactorcolor,
									  graphics::BlendParam _sfactoralpha,
									  graphics::BlendParam _dfactoralpha)
{
	if (g_metal == nullptr) return;
	g_metal->srcBlendRGB = _sfactorcolor;
	g_metal->dstBlendRGB = _dfactorcolor;
	g_metal->srcBlendA = _sfactoralpha;
	g_metal->dstBlendA = _dfactoralpha;
}

void ContextImpl::setBlendColor(f32 _red, f32 _green, f32 _blue, f32 _alpha)
{
	if (g_metal == nullptr) return;
	g_metal->blendColor[0] = _red;
	g_metal->blendColor[1] = _green;
	g_metal->blendColor[2] = _blue;
	g_metal->blendColor[3] = _alpha;
}

void ContextImpl::clearColorBuffer(f32 _red, f32 _green, f32 _blue, f32 _alpha)
{
	if (g_metal == nullptr) return;
	const float rgba[4] = { _red, _green, _blue, _alpha };
	g_metal->endRenderEncoder();
	g_metal->ensureRenderEncoder(true, rgba, false);
}

void ContextImpl::clearDepthBuffer()
{
	if (g_metal == nullptr) return;
	bool prevScissor = g_metal->scissorEnabled;
	g_metal->scissorEnabled = false;
	g_metal->endRenderEncoder();
	g_metal->ensureRenderEncoder(false, nullptr, true);

	DepthBuffer * pDepthBuffer = depthBufferList().getCurrent();
	if (pDepthBuffer != nullptr && pDepthBuffer->m_pDepthBufferTexture != nullptr) {
		u32 handle = u32(pDepthBuffer->m_pDepthBufferTexture->name);
		auto it = g_metal->textures.find(handle);
		if (it != g_metal->textures.end() && it->second.texture != nil) {
			g_metal->clearDepthTexture(it->second.texture);
		}
	}

	g_metal->scissorEnabled = prevScissor;
}

void ContextImpl::setPolygonOffset(f32 _factor, f32 _units)
{
	if (g_metal == nullptr) return;
	g_metal->polyFactor = _factor;
	g_metal->polyUnits = _units;
}

/*---------------Texture Methods-------------*/

graphics::ObjectHandle ContextImpl::createTexture(graphics::Parameter /*_target*/)
{
	if (g_metal == nullptr) return graphics::ObjectHandle::null;
	u32 id = g_metal->nextTexId++;
	g_metal->textures[id] = MetalTexObj{};
	return graphics::ObjectHandle(id);
}

void ContextImpl::deleteTexture(graphics::ObjectHandle _name)
{
	if (g_metal == nullptr || !_name.isNotNull()) return;
	g_metal->textures.erase(u32(_name));
}

static MTLPixelFormat chooseMTLPixelFormat(graphics::InternalColorFormatParam _internalFormat,
										   graphics::ColorFormatParam _format,
										   graphics::DatatypeParam _type)
{
	if (_internalFormat == graphics::internalcolorFormat::DEPTH ||
		_format == graphics::colorFormat::DEPTH) {
		return MTLPixelFormatDepth32Float;
	}
	if (u32(_internalFormat) == 0x8236/*GL_R32UI*/ || u32(_format) == 0x8D94/*GL_RED_INTEGER*/ || u32(_internalFormat) == 12u || u32(_format) == 5u) {
		return MTLPixelFormatR32Uint;
	}
	if (_internalFormat == graphics::internalcolorFormat::LUMINANCE ||
		_format == graphics::colorFormat::RED ||
		_format == graphics::colorFormat::LUMINANCE ||
		u32(_internalFormat) == 0x8229/*GL_R8*/ ||
		u32(_internalFormat) == 1u) {
		return MTLPixelFormatR8Unorm;
	}
	if (u32(_internalFormat) == 0x822E/*GL_R32F*/ || u32(_internalFormat) == 0x8814/*GL_RGBA32F*/ ||
		_internalFormat == graphics::internalcolorFormat::R16F || _internalFormat == graphics::internalcolorFormat::RG32F ||
		_type == graphics::datatype::FLOAT) {
		return MTLPixelFormatRGBA32Float;
	}
	return MTLPixelFormatRGBA8Unorm;
}

static void convertUploadPixels(const void * _src, u32 _width, u32 _height,
								graphics::ColorFormatParam _format, graphics::DatatypeParam _type,
								MTLPixelFormat _mtlFormat, std::vector<u8> & _staging,
								const void *& _outPtr, u32 & _outBytesPerRow)
{
	const u32 numPixels = _width * _height;
	if (_mtlFormat == MTLPixelFormatR8Unorm) {
		_outPtr = _src;
		_outBytesPerRow = _width;
		return;
	}
	if (_mtlFormat == MTLPixelFormatR32Uint || _mtlFormat == MTLPixelFormatR32Float) {
		_outPtr = _src;
		_outBytesPerRow = _width * 4;
		return;
	}
	if (_mtlFormat == MTLPixelFormatRGBA32Float) {
		_outPtr = _src;
		_outBytesPerRow = _width * 16;
		return;
	}

	// Target is MTLPixelFormatRGBA8Unorm
	_outBytesPerRow = _width * 4;
	if (_type == graphics::datatype::UNSIGNED_BYTE && _format == graphics::colorFormat::RGBA) {
		_outPtr = _src;
		return;
	}
	_staging.resize(numPixels * 4);
	u8 * dst = _staging.data();
	if (_type == graphics::datatype::UNSIGNED_SHORT_4_4_4_4) {
		const u16 * src = static_cast<const u16*>(_src);
		for (u32 i = 0; i < numPixels; ++i) {
			u16 p = src[i];
			u8 r = (p >> 12) & 0xF;
			u8 g = (p >> 8) & 0xF;
			u8 b = (p >> 4) & 0xF;
			u8 a = p & 0xF;
			dst[i * 4 + 0] = (r << 4) | r;
			dst[i * 4 + 1] = (g << 4) | g;
			dst[i * 4 + 2] = (b << 4) | b;
			dst[i * 4 + 3] = (a << 4) | a;
		}
	} else if (_type == graphics::datatype::UNSIGNED_SHORT_5_5_5_1) {
		const u16 * src = static_cast<const u16*>(_src);
		for (u32 i = 0; i < numPixels; ++i) {
			u16 p = src[i];
			u8 r = (p >> 11) & 0x1F;
			u8 g = (p >> 6) & 0x1F;
			u8 b = (p >> 1) & 0x1F;
			u8 a = p & 0x1;
			dst[i * 4 + 0] = (r << 3) | (r >> 2);
			dst[i * 4 + 1] = (g << 3) | (g >> 2);
			dst[i * 4 + 2] = (b << 3) | (b >> 2);
			dst[i * 4 + 3] = a ? 255 : 0;
		}
	} else if (_type == graphics::datatype::UNSIGNED_SHORT_5_6_5) {
		const u16 * src = static_cast<const u16*>(_src);
		for (u32 i = 0; i < numPixels; ++i) {
			u16 p = src[i];
			u8 r = (p >> 11) & 0x1F;
			u8 g = (p >> 5) & 0x3F;
			u8 b = p & 0x1F;
			dst[i * 4 + 0] = (r << 3) | (r >> 2);
			dst[i * 4 + 1] = (g << 2) | (g >> 4);
			dst[i * 4 + 2] = (b << 3) | (b >> 2);
			dst[i * 4 + 3] = 255;
		}
	} else if (_format == graphics::colorFormat::RG && _type == graphics::datatype::UNSIGNED_BYTE) {
		const u8 * src = static_cast<const u8*>(_src);
		for (u32 i = 0; i < numPixels; ++i) {
			dst[i * 4 + 0] = src[i * 2 + 0];
			dst[i * 4 + 1] = src[i * 2 + 1];
			dst[i * 4 + 2] = 0;
			dst[i * 4 + 3] = 255;
		}
	} else {
		memcpy(dst, _src, numPixels * 4);
	}
	_outPtr = dst;
}

void ContextImpl::init2DTexture(const graphics::Context::InitTextureParams & _params)
{
	if (g_metal == nullptr || !_params.handle.isNotNull()) return;
	if (_params.width == 0 || _params.height == 0) return;

	MetalTexObj & obj = g_metal->textures[u32(_params.handle)];
	MTLPixelFormat fmt = chooseMTLPixelFormat(_params.internalFormat, _params.format, _params.dataType);

	if (obj.texture == nil || _params.mipMapLevel == 0 || obj.width != _params.width || obj.height != _params.height || obj.pixelFormat != fmt) {
		if (_params.mipMapLevel == 0) {
			MTLTextureDescriptor * desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:fmt
																							 width:_params.width
																							height:_params.height
																						 mipmapped:(_params.mipMapLevels > 1)];
			if (_params.mipMapLevels > 1)
				desc.mipmapLevelCount = _params.mipMapLevels;
			desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
			desc.storageMode = MTLStorageModeShared;
			obj.texture = [g_metal->device newTextureWithDescriptor:desc];
			obj.width = _params.width;
			obj.height = _params.height;
			obj.pixelFormat = fmt;
			obj.needsClear = (fmt == MTLPixelFormatDepth32Float);
			if (fmt == MTLPixelFormatDepth32Float) {
				g_metal->clearDepthTexture(obj.texture);
				obj.needsClear = false;
			}
		}
	}

	if (_params.data != nullptr && obj.texture != nil && fmt != MTLPixelFormatDepth32Float) {
		std::vector<u8> staging;
		const void * uploadPtr = nullptr;
		u32 bytesPerRow = 0;
		convertUploadPixels(_params.data, _params.width, _params.height, _params.format, _params.dataType, fmt, staging, uploadPtr, bytesPerRow);
		if (uploadPtr != nullptr && _params.mipMapLevel < obj.texture.mipmapLevelCount) {
			[obj.texture replaceRegion:MTLRegionMake2D(0, 0, _params.width, _params.height)
						   mipmapLevel:_params.mipMapLevel
							 withBytes:uploadPtr
						   bytesPerRow:bytesPerRow];
		}
	}

	u32 unit = u32(_params.textureUnitIndex);
	if (unit < 8)
		g_metal->boundTex[unit] = _params.handle;
}

void ContextImpl::update2DTexture(const graphics::Context::UpdateTextureDataParams & _params)
{
	if (g_metal == nullptr || !_params.handle.isNotNull() || _params.data == nullptr) return;
	if (_params.width == 0 || _params.height == 0) return;

	auto it = g_metal->textures.find(u32(_params.handle));
	if (it == g_metal->textures.end() || it->second.texture == nil) return;
	MetalTexObj & obj = it->second;
	if (obj.pixelFormat == MTLPixelFormatDepth32Float) return;

	std::vector<u8> staging;
	const void * uploadPtr = nullptr;
	u32 bytesPerRow = 0;
	convertUploadPixels(_params.data, _params.width, _params.height, _params.format, _params.dataType, obj.pixelFormat, staging, uploadPtr, bytesPerRow);
	if (uploadPtr != nullptr && _params.mipMapLevel < obj.texture.mipmapLevelCount) {
		[obj.texture replaceRegion:MTLRegionMake2D(_params.x, _params.y, _params.width, _params.height)
					   mipmapLevel:_params.mipMapLevel
						 withBytes:uploadPtr
					   bytesPerRow:bytesPerRow];
	}
}

void ContextImpl::setTextureParameters(const graphics::Context::TexParameters & _parameters)
{
	if (g_metal == nullptr || !_parameters.handle.isNotNull()) return;
	auto it = g_metal->textures.find(u32(_parameters.handle));
	if (it == g_metal->textures.end()) return;
	MetalTexObj & obj = it->second;
	if (_parameters.minFilter.isValid()) obj.minFilter = _parameters.minFilter;
	if (_parameters.magFilter.isValid()) obj.magFilter = _parameters.magFilter;
	if (_parameters.wrapS.isValid()) obj.wrapS = _parameters.wrapS;
	if (_parameters.wrapT.isValid()) obj.wrapT = _parameters.wrapT;
	u32 unit = u32(_parameters.textureUnitIndex);
	if (unit < 8)
		g_metal->boundTex[unit] = _parameters.handle;
}

void ContextImpl::bindTexture(const graphics::Context::BindTextureParameters & _params)
{
	if (g_metal == nullptr) return;
	u32 unit = u32(_params.textureUnitIndex);
	if (unit < 8)
		g_metal->boundTex[unit] = _params.texture;
}

void ContextImpl::setTextureUnpackAlignment(s32 _param)
{
	if (g_metal != nullptr)
		g_metal->unpackAlignment = _param;
}

s32 ContextImpl::getTextureUnpackAlignment() const
{
	return g_metal != nullptr ? g_metal->unpackAlignment : 4;
}

s32 ContextImpl::getMaxTextureSize() const
{
	return 8192;
}

void ContextImpl::bindImageTexture(const graphics::Context::BindImageTextureParameters & /*_params*/)
{
}

u32 ContextImpl::convertInternalTextureFormat(u32 _format) const
{
	return _format;
}

void ContextImpl::textureBarrier()
{
}

/*---------------Framebuffer Methods-------------*/

struct MetalFramebufferTextureFormats : public graphics::FramebufferTextureFormats
{
	MetalFramebufferTextureFormats()
	{
		colorInternalFormat = graphics::internalcolorFormat::RGBA8;
		colorFormat = graphics::colorFormat::RGBA;
		colorType = graphics::datatype::UNSIGNED_BYTE;
		colorFormatBytes = 4;

		monochromeInternalFormat = graphics::InternalColorFormatParam(0x8229/*GL_R8*/);
		monochromeFormat = graphics::colorFormat::RED;
		monochromeType = graphics::datatype::UNSIGNED_BYTE;
		monochromeFormatBytes = 1;

		depthInternalFormat = graphics::internalcolorFormat::DEPTH;
		depthFormat = graphics::colorFormat::DEPTH;
		depthType = graphics::datatype::FLOAT;
		depthFormatBytes = 4;

		depthImageInternalFormat = graphics::InternalColorFormatParam(0x822E/*GL_R32F*/);
		depthImageFormat = graphics::colorFormat::RED;
		depthImageType = graphics::datatype::FLOAT;
		depthImageFormatBytes = 4;

		lutInternalFormat = graphics::InternalColorFormatParam(0x8236/*GL_R32UI*/);
		lutFormat = graphics::ColorFormatParam(0x8D94/*GL_RED_INTEGER*/);
		lutType = graphics::datatype::UNSIGNED_INT;
		lutFormatBytes = 4;

		noiseInternalFormat = graphics::InternalColorFormatParam(0x8229/*GL_R8*/);
		noiseFormat = graphics::colorFormat::RED;
		noiseType = graphics::datatype::UNSIGNED_BYTE;
		noiseFormatBytes = 1;
	}
};

graphics::FramebufferTextureFormats * ContextImpl::getFramebufferTextureFormats()
{
	return new MetalFramebufferTextureFormats();
}

graphics::ObjectHandle ContextImpl::createFramebuffer()
{
	if (g_metal == nullptr) return graphics::ObjectHandle::null;
	u32 id = g_metal->nextFBOId++;
	g_metal->fbos[id] = MetalFBO{};
	return graphics::ObjectHandle(id);
}

void ContextImpl::deleteFramebuffer(graphics::ObjectHandle _name)
{
	if (g_metal == nullptr || !_name.isNotNull()) return;
	if (g_metal->activeEncoderFBO == _name)
		g_metal->endRenderEncoder();
	g_metal->fbos.erase(u32(_name));
}

void ContextImpl::bindFramebuffer(graphics::BufferTargetParam _target, graphics::ObjectHandle _name)
{
	if (g_metal == nullptr) return;
	if (_target == graphics::bufferTarget::FRAMEBUFFER || _target == graphics::bufferTarget::DRAW_FRAMEBUFFER) {
		if (g_metal->drawFBO != _name) {
			g_metal->endRenderEncoder();
			g_metal->drawFBO = _name;
		}
	}
	if (_target == graphics::bufferTarget::FRAMEBUFFER || _target == graphics::bufferTarget::READ_FRAMEBUFFER) {
		g_metal->readFBO = _name;
	}
}

graphics::ObjectHandle ContextImpl::createRenderbuffer()
{
	if (g_metal == nullptr) return graphics::ObjectHandle::null;
	u32 id = g_metal->nextRBOId++;
	g_metal->textures[id] = MetalTexObj{};
	return graphics::ObjectHandle(id);
}

void ContextImpl::initRenderbuffer(const graphics::Context::InitRenderbufferParams & _params)
{
	if (g_metal == nullptr || !_params.handle.isNotNull()) return;
	graphics::Context::InitTextureParams texParams;
	texParams.handle = _params.handle;
	texParams.width = _params.width;
	texParams.height = _params.height;
	texParams.internalFormat = _params.format;
	texParams.format = (_params.format == graphics::internalcolorFormat::DEPTH)
		? graphics::colorFormat::DEPTH : graphics::colorFormat::RGBA;
	texParams.dataType = graphics::datatype::FLOAT;
	init2DTexture(texParams);
}

void ContextImpl::addFrameBufferRenderTarget(const graphics::Context::FrameBufferRenderTarget & _params)
{
	if (g_metal == nullptr) return;
	g_metal->endRenderEncoder();
	MetalFBO & fbo = g_metal->fbos[u32(_params.bufferHandle)];
	if (_params.attachment == graphics::bufferAttachment::COLOR_ATTACHMENT0) {
		fbo.colorTex = _params.textureHandle;
	} else if (_params.attachment == graphics::bufferAttachment::DEPTH_ATTACHMENT) {
		fbo.depthTex = _params.textureHandle;
		fbo.isRenderbufferDepth = (_params.textureTarget == graphics::textureTarget::RENDERBUFFER);
	}
}

bool ContextImpl::blitFramebuffers(const graphics::Context::BlitFramebuffersParams & _params)
{
	if (g_metal == nullptr) return false;
	auto srcFboIt = g_metal->fbos.find(u32(_params.readBuffer));
	auto dstFboIt = g_metal->fbos.find(u32(_params.drawBuffer));
	if (srcFboIt == g_metal->fbos.end() || dstFboIt == g_metal->fbos.end())
		return false;

	const s32 srcW = std::abs(_params.srcX1 - _params.srcX0);
	const s32 srcH = std::abs(_params.srcY1 - _params.srcY0);
	const s32 dstW = std::abs(_params.dstX1 - _params.dstX0);
	const s32 dstH = std::abs(_params.dstY1 - _params.dstY0);
	if (srcW <= 0 || srcH <= 0 || dstW <= 0 || dstH <= 0)
		return false;

	// If dimensions match and not inverted, use MTLBlitCommandEncoder if same format
	bool is1to1 = (_params.srcX0 < _params.srcX1) && (_params.srcY0 < _params.srcY1) &&
				  (_params.dstX0 < _params.dstX1) && (_params.dstY0 < _params.dstY1) &&
				  (srcW == dstW) && (srcH == dstH);

	if (is1to1) {
		graphics::ObjectHandle srcTexH = ((u32(_params.mask) & u32(graphics::blitMask::DEPTH_BUFFER)) != 0)
			? srcFboIt->second.depthTex : srcFboIt->second.colorTex;
		graphics::ObjectHandle dstTexH = ((u32(_params.mask) & u32(graphics::blitMask::DEPTH_BUFFER)) != 0)
			? dstFboIt->second.depthTex : dstFboIt->second.colorTex;
		auto sIt = g_metal->textures.find(u32(srcTexH));
		auto dIt = g_metal->textures.find(u32(dstTexH));
		if (sIt != g_metal->textures.end() && dIt != g_metal->textures.end() &&
			sIt->second.texture != nil && dIt->second.texture != nil &&
			sIt->second.pixelFormat == dIt->second.pixelFormat) {
			u32 copyW = std::min<u32>(srcW, std::min<u32>(sIt->second.width - _params.srcX0, dIt->second.width - _params.dstX0));
			u32 copyH = std::min<u32>(srcH, std::min<u32>(sIt->second.height - _params.srcY0, dIt->second.height - _params.dstY0));
			if (copyW > 0 && copyH > 0) {
				g_metal->endRenderEncoder();
				g_metal->ensureCommandBuffer();
				id<MTLBlitCommandEncoder> blit = [g_metal->cmdBuffer blitCommandEncoder];
				[blit copyFromTexture:sIt->second.texture
						  sourceSlice:0
						  sourceLevel:0
						 sourceOrigin:MTLOriginMake(_params.srcX0, _params.srcY0, 0)
						   sourceSize:MTLSizeMake(copyW, copyH, 1)
							toTexture:dIt->second.texture
					 destinationSlice:0
					 destinationLevel:0
					destinationOrigin:MTLOriginMake(_params.dstX0, _params.dstY0, 0)];
				[blit endEncoding];
				return true;
			}
		}
	}

	// Return false so GraphicsDrawer::blitOrCopyTexturedRect falls back to copyTexturedRect!
	return false;
}

void ContextImpl::setDrawBuffers(u32 /*_numBuffers*/)
{
}

graphics::PixelReadBuffer * ContextImpl::createPixelReadBuffer(size_t _sizeInBytes)
{
	return new MetalPixelReadBuffer(_sizeInBytes);
}

graphics::ColorBufferReader * ContextImpl::createColorBufferReader(CachedTexture * _pTexture)
{
	return new MetalColorBufferReader(_pTexture);
}

/*---------------Shader Factory Methods-------------*/

bool ContextImpl::isCombinerProgramBuilderObsolete()
{
	if (g_metal == nullptr) return true;
	return g_metal->combinerOptionsBits != graphics::CombinerProgram::getShaderCombinerOptionsBits();
}

void ContextImpl::resetCombinerProgramBuilder()
{
	if (g_metal != nullptr)
		g_metal->combinerOptionsBits = graphics::CombinerProgram::getShaderCombinerOptionsBits();
}

graphics::CombinerProgram * ContextImpl::createCombinerProgram(Combiner & _color, Combiner & _alpha, const CombinerKey & _key)
{
	return new MetalCombinerProgram(_color, _alpha, _key);
}

bool ContextImpl::saveShadersStorage(const graphics::Combiners & /*_combiners*/)
{
	return false;
}

bool ContextImpl::loadShadersStorage(graphics::Combiners & /*_combiners*/)
{
	return false;
}

graphics::ShaderProgram * ContextImpl::createDepthFogShader()
{
	return new MetalSpecialShader(MetalShaderMode::DepthFog);
}

graphics::TexrectDrawerShaderProgram * ContextImpl::createTexrectDrawerDrawShader()
{
	return new MetalTexrectDrawerShader();
}

graphics::ShaderProgram * ContextImpl::createTexrectDrawerClearShader()
{
	return new MetalSpecialShader(MetalShaderMode::TexrectDrawerClear);
}

graphics::ShaderProgram * ContextImpl::createTexrectUpscaleCopyShader()
{
	return new MetalSpecialShader(MetalShaderMode::TexrectUpscaleCopy);
}

graphics::ShaderProgram * ContextImpl::createTexrectColorAndDepthUpscaleCopyShader()
{
	return new MetalSpecialShader(MetalShaderMode::TexrectColorAndDepthUpscaleCopy);
}

graphics::ShaderProgram * ContextImpl::createTexrectDownscaleCopyShader()
{
	return new MetalSpecialShader(MetalShaderMode::TexrectDownscaleCopy);
}

graphics::ShaderProgram * ContextImpl::createTexrectColorAndDepthDownscaleCopyShader()
{
	return new MetalSpecialShader(MetalShaderMode::TexrectColorAndDepthDownscaleCopy);
}

graphics::ShaderProgram * ContextImpl::createGammaCorrectionShader()
{
	return new MetalSpecialShader(MetalShaderMode::GammaCorrection);
}

graphics::ShaderProgram * ContextImpl::createFXAAShader()
{
	return new MetalSpecialShader(MetalShaderMode::FXAA);
}

graphics::TextDrawerShaderProgram * ContextImpl::createTextDrawerShader()
{
	return new MetalTextDrawerShader();
}

/*---------------Draw Methods-------------*/

void ContextImpl::resetShaderProgram()
{
	if (g_metal != nullptr)
		g_metal->shaderMode = MetalShaderMode::Combiner;
}

static bool s_dumpFrameActive = false;
static uint32_t s_frameDrawIndex = 0;

static void encodeDrawCall(const std::vector<MetalVertex> & _verts, MTLPrimitiveType _primType)
{
	if (g_metal == nullptr || _verts.empty()) return;

	id<MTLRenderCommandEncoder> enc = g_metal->ensureRenderEncoder();
	if (enc == nil) return;

	auto fboIt = g_metal->fbos.find(u32(g_metal->drawFBO));
	if (fboIt == g_metal->fbos.end()) return;
	auto colIt = g_metal->textures.find(u32(fboIt->second.colorTex));
	if (colIt == g_metal->textures.end() || colIt->second.texture == nil) return;

	const u32 targetW = colIt->second.width;
	const u32 targetH = colIt->second.height;
	MTLPixelFormat colorFmt = colIt->second.pixelFormat;
	MTLPixelFormat depthFmt = MTLPixelFormatInvalid;
	if (fboIt->second.depthTex.isNotNull()) {
		auto depIt = g_metal->textures.find(u32(fboIt->second.depthTex));
		if (depIt != g_metal->textures.end() && depIt->second.texture != nil &&
			depIt->second.width == targetW && depIt->second.height == targetH) {
			depthFmt = depIt->second.pixelFormat;
		}
	}

	bool writesShaderDepth = (g_metal->shaderMode == MetalShaderMode::TexrectColorAndDepthUpscaleCopy ||
							  g_metal->shaderMode == MetalShaderMode::TexrectColorAndDepthDownscaleCopy ||
							  (g_metal->shaderMode == MetalShaderMode::TexrectDrawerDraw && g_metal->uniforms.uEnableFragmentDepthWrite != 0) ||
							  (g_metal->shaderMode == MetalShaderMode::Combiner && g_metal->uniforms.uEnableFragmentDepthWrite != 0));

	id<MTLRenderPipelineState> pso = g_metal->getPipeline(colorFmt, depthFmt, writesShaderDepth);
	if (pso == nil) return;
	[enc setRenderPipelineState:pso];

	bool forceDepthWrite = (g_metal->shaderMode == MetalShaderMode::TexrectColorAndDepthUpscaleCopy ||
							g_metal->shaderMode == MetalShaderMode::TexrectColorAndDepthDownscaleCopy);
	id<MTLDepthStencilState> dss = g_metal->getDepthState(depthFmt != MTLPixelFormatInvalid, forceDepthWrite);
	if (dss != nil)
		[enc setDepthStencilState:dss];

	[enc setFrontFacingWinding:MTLWindingCounterClockwise];
	MTLCullMode mtlCull = MTLCullModeNone;
	if (g_metal->cullFaceEnabled) {
		if (g_metal->cullMode == graphics::cullMode::BACK)
			mtlCull = MTLCullModeBack;
		else if (g_metal->cullMode == graphics::cullMode::FRONT)
			mtlCull = MTLCullModeFront;
	}
	[enc setCullMode:mtlCull];

	[enc setDepthClipMode:(GBI.isNoN() || g_metal->clampMode == graphics::ClampMode::NoNearPlaneClipping)
		? MTLDepthClipModeClamp : MTLDepthClipModeClip];

	if (g_metal->polygonOffsetEnabled) {
		[enc setDepthBias:g_metal->polyUnits slopeScale:g_metal->polyFactor clamp:0.0f];
	} else {
		[enc setDepthBias:0.0f slopeScale:0.0f clamp:0.0f];
	}

	[enc setBlendColorRed:g_metal->blendColor[0]
					green:g_metal->blendColor[1]
					 blue:g_metal->blendColor[2]
					alpha:g_metal->blendColor[3]];

	// Viewport & Scissor (Direct 1:1 Metal window coordinates)
	MTLViewport vp;
	vp.originX = double(g_metal->vpX);
	vp.originY = double(g_metal->vpY);
	vp.width = double(std::max<s32>(1, g_metal->vpW));
	vp.height = double(std::max<s32>(1, g_metal->vpH));
	vp.znear = 0.0;
	vp.zfar = 1.0;
	[enc setViewport:vp];

	MTLScissorRect sc;
	if (g_metal->scissorEnabled) {
		s32 x0 = clampVal<s32>(g_metal->scX, 0, targetW);
		s32 y0 = clampVal<s32>(g_metal->scY, 0, targetH);
		s32 x1 = clampVal<s32>(g_metal->scX + g_metal->scW, x0, targetW);
		s32 y1 = clampVal<s32>(g_metal->scY + g_metal->scH, y0, targetH);
		sc.x = NSUInteger(x0);
		sc.y = NSUInteger(y0);
		sc.width = NSUInteger(x1 - x0);
		sc.height = NSUInteger(y1 - y0);
	} else {
		sc.x = 0;
		sc.y = 0;
		sc.width = targetW;
		sc.height = targetH;
	}
	if (sc.width == 0 || sc.height == 0) return;
	[enc setScissorRect:sc];

	if (s_dumpFrameActive) {
		FILE * f = fopen("/tmp/frame_dump.log", "a");
		if (f) {
			float minX = _verts[0].x, maxX = _verts[0].x, minY = _verts[0].y, maxY = _verts[0].y;
			for (const auto & v : _verts) {
				if (v.x < minX) minX = v.x;
				if (v.x > maxX) maxX = v.x;
				if (v.y < minY) minY = v.y;
				if (v.y > maxY) maxY = v.y;
			}
			fprintf(f, "DRAW #%u: FBO=%u target=(%ux%u) isRect=%d sc=(%d,%d %dx%d) vp=(%d,%d %dx%d) verts=%zu X=[%.2f,%.2f] Y=[%.2f,%.2f] depthFmt=%u depthTest=%d depthWrite=%d cull=%d blend=%d shaderMode=%d boundTex=[%u,%u]\n",
				++s_frameDrawIndex, u32(g_metal->drawFBO), targetW, targetH, g_metal->uniforms.uIsRect,
				int(sc.x), int(sc.y), int(sc.width), int(sc.height),
				int(vp.originX), int(vp.originY), int(vp.width), int(vp.height),
				_verts.size(), minX, maxX, minY, maxY, (unsigned int)depthFmt,
				g_metal->depthTestEnabled ? 1 : 0, g_metal->depthWriteEnabled ? 1 : 0,
				g_metal->cullFaceEnabled ? 1 : 0, g_metal->blendEnabled ? 1 : 0, int(g_metal->shaderMode),
				u32(g_metal->boundTex[0]), u32(g_metal->boundTex[1]));
			fclose(f);
		}
	}

	static FILE * s_bootLog = fopen("/tmp/gliden64_boot.log", "a");
	static uint64_t s_drawCount = 0;
	if (s_bootLog && s_drawCount < 1000) {
		s_drawCount++;
		float minX = _verts[0].x, maxX = _verts[0].x, minY = _verts[0].y, maxY = _verts[0].y;
		for (const auto & v : _verts) {
			if (v.x < minX) minX = v.x;
			if (v.x > maxX) maxX = v.x;
			if (v.y < minY) minY = v.y;
			if (v.y > maxY) maxY = v.y;
		}
		fprintf(s_bootLog, "DRAW #%llu: FBO=%u target=(%ux%u) isRect=%d sc=(%d,%d %dx%d) vp=(%d,%d %dx%d) verts=%zu X=[%.2f,%.2f] Y=[%.2f,%.2f]\n",
			s_drawCount, u32(g_metal->drawFBO), targetW, targetH, g_metal->uniforms.uIsRect,
			int(sc.x), int(sc.y), int(sc.width), int(sc.height),
			int(vp.originX), int(vp.originY), int(vp.width), int(vp.height),
			_verts.size(), minX, maxX, minY, maxY);
		if (minX > 0.4f && g_metal->uniforms.uIsRect != 0 && s_drawCount < 200) {
			void * bt[8];
			int n = backtrace(bt, 8);
			char ** syms = backtrace_symbols(bt, n);
			for (int i = 0; i < n; ++i) fprintf(s_bootLog, "    BT %d: %s\n", i, syms[i]);
			free(syms);
		}
		fflush(s_bootLog);
	}

	// Bind textures 0..5 and samplers 0..1
	for (u32 slot = 0; slot < 6; ++slot) {
		bool expectUint = (slot == 4 || slot == 5);
		id<MTLTexture> tex = expectUint ? g_metal->dummyUintTex : g_metal->dummyFloatTex;
		MetalTexObj texObj{};
		graphics::ObjectHandle h = g_metal->boundTex[slot];
		if (h.isNotNull()) {
			auto tIt = g_metal->textures.find(u32(h));
			if (tIt != g_metal->textures.end() && tIt->second.texture != nil) {
				bool isUintTex = (tIt->second.pixelFormat == MTLPixelFormatR32Uint);
				if (isUintTex == expectUint) {
					tex = tIt->second.texture;
					texObj = tIt->second;
				}
			}
		}
		[enc setFragmentTexture:tex atIndex:slot];
		if (slot < 2) {
			id<MTLSamplerState> smp = g_metal->getSampler(texObj);
			[enc setFragmentSamplerState:smp atIndex:slot];
		}
	}

	// Upload uniforms & vertices
	[enc setVertexBytes:&g_metal->uniforms length:sizeof(MetalUniforms) atIndex:1];
	[enc setFragmentBytes:&g_metal->uniforms length:sizeof(MetalUniforms) atIndex:1];

	const size_t vtxBytes = _verts.size() * sizeof(MetalVertex);
	if (vtxBytes <= 4096) {
		[enc setVertexBytes:_verts.data() length:vtxBytes atIndex:0];
	} else {
		id<MTLBuffer> vbuf = [g_metal->device newBufferWithBytes:_verts.data()
														  length:vtxBytes
														 options:MTLResourceStorageModeShared];
		[enc setVertexBuffer:vbuf offset:0 atIndex:0];
	}

	[enc drawPrimitives:_primType vertexStart:0 vertexCount:_verts.size()];
}

static void fillMetalVertexFromSP(MetalVertex & dst, const SPVertex & src, bool _flatColors, f32 _hwLight)
{
	dst.x = src.x;
	dst.y = src.y;
	dst.z = src.z;
	dst.w = src.w;
	if (_flatColors) {
		dst.r = src.flat_r;
		dst.g = src.flat_g;
		dst.b = src.flat_b;
		dst.a = src.flat_a;
	} else {
		dst.r = src.r;
		dst.g = src.g;
		dst.b = src.b;
		dst.a = src.a;
	}
	dst.s0 = src.s;
	dst.t0 = src.t;
	dst.s1 = src.s;
	dst.t1 = src.t;
	dst.modify[0] = (src.modify & MODIFY_XY) ? 1.0f : 0.0f;
	dst.modify[1] = (src.modify & MODIFY_Z) ? 1.0f : 0.0f;
	dst.modify[2] = (src.modify & MODIFY_ST) ? 1.0f : 0.0f;
	dst.modify[3] = (src.modify & MODIFY_RGBA) ? 1.0f : 0.0f;
	dst.bc0 = src.bc0;
	dst.bc1 = src.bc1;
	dst.numLights = _hwLight;
	dst.isRect = 0.0f;
}

void ContextImpl::drawTriangles(const graphics::Context::DrawTriangleParameters & _params)
{
	if (g_metal == nullptr || _params.vertices == nullptr || _params.verticesCount == 0) return;

	syncMetalUniforms(false, _params.combiner);

	const f32 hwLight = isHWLightingAllowed() ? f32(_params.vertices[0].HWLight) : 0.0f;
	std::vector<MetalVertex> verts;
	if (_params.elements != nullptr && _params.elementsCount > 0) {
		verts.resize(_params.elementsCount);
		const u16 * elems = reinterpret_cast<const u16 *>(_params.elements);
		for (u32 i = 0; i < _params.elementsCount; ++i) {
			u16 idx = elems[i];
			const SPVertex & sv = _params.vertices[idx < _params.verticesCount ? idx : 0];
			fillMetalVertexFromSP(verts[i], sv, _params.flatColors, hwLight);
		}
	} else {
		verts.resize(_params.verticesCount);
		for (u32 i = 0; i < _params.verticesCount; ++i) {
			fillMetalVertexFromSP(verts[i], _params.vertices[i], _params.flatColors, hwLight);
		}
	}

	MTLPrimitiveType prim = MTLPrimitiveTypeTriangle;
	if (_params.mode == graphics::drawmode::TRIANGLE_STRIP)
		prim = MTLPrimitiveTypeTriangleStrip;
	else if (_params.mode == graphics::drawmode::LINES)
		prim = MTLPrimitiveTypeLine;

	encodeDrawCall(verts, prim);
}

void ContextImpl::drawRects(const graphics::Context::DrawRectParameters & _params)
{
	if (g_metal == nullptr || _params.vertices == nullptr || _params.verticesCount == 0) return;

	syncMetalUniforms(true, _params.combiner);

	std::vector<MetalVertex> verts(_params.verticesCount);
	for (u32 i = 0; i < _params.verticesCount; ++i) {
		const RectVertex & rv = _params.vertices[i];
		MetalVertex & mv = verts[i];
		mv.x = rv.x;
		mv.y = rv.y;
		mv.z = rv.z;
		mv.w = rv.w;
		mv.r = gDP.rectColor.r;
		mv.g = gDP.rectColor.g;
		mv.b = gDP.rectColor.b;
		mv.a = gDP.rectColor.a;
		mv.s0 = rv.s0;
		mv.t0 = rv.t0;
		mv.s1 = rv.s1;
		mv.t1 = rv.t1;
		mv.modify[0] = mv.modify[1] = mv.modify[2] = mv.modify[3] = 0.0f;
		mv.bc0 = rv.bc0;
		mv.bc1 = rv.bc1;
		mv.numLights = 0.0f;
		mv.isRect = 1.0f;
	}

	MTLPrimitiveType prim = (_params.mode == graphics::drawmode::TRIANGLE_STRIP)
		? MTLPrimitiveTypeTriangleStrip : MTLPrimitiveTypeTriangle;
	encodeDrawCall(verts, prim);
}

void ContextImpl::drawLine(f32 /*_width*/, SPVertex * _vertices)
{
	if (g_metal == nullptr || _vertices == nullptr) return;
	syncMetalUniforms(false, currentCombiner());
	std::vector<MetalVertex> verts(2);
	fillMetalVertexFromSP(verts[0], _vertices[0], false, 0.0f);
	fillMetalVertexFromSP(verts[1], _vertices[1], false, 0.0f);
	encodeDrawCall(verts, MTLPrimitiveTypeLine);
}

f32 ContextImpl::getMaxLineWidth()
{
	return 1.0f;
}

/*---------------Misc & Presentation Methods-------------*/

s32 ContextImpl::getMaxMSAALevel()
{
	return 0;
}

bool ContextImpl::isSupported(graphics::SpecialFeatures _feature) const
{
	switch (_feature) {
	case graphics::SpecialFeatures::BlitFramebuffer:
		return true;
	case graphics::SpecialFeatures::WeakBlitFramebuffer:
		return true;
	case graphics::SpecialFeatures::Multisampling:
		return false;
	case graphics::SpecialFeatures::ImageTextures:
		return false;
	case graphics::SpecialFeatures::ShaderProgramBinary:
		return false;
	case graphics::SpecialFeatures::DepthFramebufferTextures:
		return true;
	case graphics::SpecialFeatures::IntegerTextures:
		return true;
	case graphics::SpecialFeatures::ClipControl:
		return true;
	case graphics::SpecialFeatures::FramebufferFetchDepth:
		return false;
	case graphics::SpecialFeatures::TextureBarrier:
		return false;
	case graphics::SpecialFeatures::EglImage:
		return false;
	case graphics::SpecialFeatures::EglImageFramebuffer:
		return false;
	case graphics::SpecialFeatures::DualSourceBlending:
		return false;
	case graphics::SpecialFeatures::FramebufferFetchColor:
		return false;
	}
	return false;
}

bool ContextImpl::isError() const
{
	return false;
}

bool ContextImpl::isFramebufferError() const
{
	return false;
}

void ContextImpl::finish()
{
	if (g_metal != nullptr)
		g_metal->flushAndWait();
}

graphics::ObjectHandle ContextImpl::getReadFramebuffer() const
{
	return g_metal != nullptr ? g_metal->readFBO : graphics::ObjectHandle::defaultFramebuffer;
}

graphics::ObjectHandle ContextImpl::getFramebufferColorTexture(graphics::ObjectHandle _fbo) const
{
	if (g_metal == nullptr) return graphics::ObjectHandle::null;
	auto it = g_metal->fbos.find(u32(_fbo));
	if (it == g_metal->fbos.end()) return graphics::ObjectHandle::null;
	return it->second.colorTex;
}

graphics::ObjectHandle ContextImpl::getFramebufferDepthTexture(graphics::ObjectHandle _fbo) const
{
	if (g_metal == nullptr) return graphics::ObjectHandle::null;
	auto it = g_metal->fbos.find(u32(_fbo));
	if (it == g_metal->fbos.end()) return graphics::ObjectHandle::null;
	return it->second.depthTex;
}

bool ContextImpl::readTexturePixels(graphics::ObjectHandle _texHandle, s32 _x, s32 _y, u32 _width, u32 _height,
									graphics::Parameter _format, graphics::Parameter /*_type*/,
									void * _dst, size_t _dstSize, bool /*_sync*/)
{
	if (g_metal == nullptr || !_texHandle.isNotNull() || _dst == nullptr || _width == 0 || _height == 0)
		return false;
	auto it = g_metal->textures.find(u32(_texHandle));
	if (it == g_metal->textures.end() || it->second.texture == nil)
		return false;

	g_metal->flushAndWait();

	id<MTLTexture> tex = it->second.texture;
	const u32 texW = it->second.width;
	const u32 texH = it->second.height;
	s32 x0 = clampVal<s32>(_x, 0, texW);
	s32 y0 = clampVal<s32>(_y, 0, texH);
	u32 copyW = std::min<u32>(_width, texW - x0);
	u32 copyH = std::min<u32>(_height, texH - y0);
	if (copyW == 0 || copyH == 0)
		return false;

	u32 bpp = 4;
	if (it->second.pixelFormat == MTLPixelFormatR8Unorm || _format == graphics::colorFormat::RED)
		bpp = 1;
	else if (it->second.pixelFormat == MTLPixelFormatRGBA32Float)
		bpp = 16;

	const size_t bytesPerRow = static_cast<size_t>(_width) * bpp;
	if (_dstSize < bytesPerRow * copyH)
		return false;

	[tex getBytes:_dst
	  bytesPerRow:bytesPerRow
	   fromRegion:MTLRegionMake2D(x0, y0, copyW, copyH)
	  mipmapLevel:0];
	return true;
}

void ContextImpl::presentDefaultFramebuffer()
{
	if (g_metal == nullptr) return;
	g_metal->endRenderEncoder();

	id<MTLTexture> dstTex = (__bridge id<MTLTexture>)Call_VidExt_Metal_GetTexture();
	if (dstTex == nil || g_metal->presentPSO == nil) {
		g_metal->flushAndWait();
		return;
	}

	auto fboIt = g_metal->fbos.find(0);
	if (fboIt == g_metal->fbos.end()) {
		g_metal->flushAndWait();
		return;
	}
	auto colIt = g_metal->textures.find(u32(fboIt->second.colorTex));
	if (colIt == g_metal->textures.end() || colIt->second.texture == nil) {
		g_metal->flushAndWait();
		return;
	}
	id<MTLTexture> srcTex = colIt->second.texture;

	if (access("/tmp/dump_frame", F_OK) == 0) {
		unlink("/tmp/dump_frame");
		s_dumpFrameActive = true;
		s_frameDrawIndex = 0;
		FILE * f = fopen("/tmp/frame_dump.log", "w");
		if (f) {
			fprintf(f, "=== START FRAME DUMP (FBO0: %lux%lu, dstTex: %lux%lu) ===\n",
				(unsigned long)srcTex.width, (unsigned long)srcTex.height,
				(unsigned long)dstTex.width, (unsigned long)dstTex.height);
			fclose(f);
		}
	} else if (s_dumpFrameActive && s_frameDrawIndex > 10) {
		s_dumpFrameActive = false;
		FILE * f = fopen("/tmp/frame_dump.log", "a");
		if (f) {
			fprintf(f, "=== END FRAME DUMP (total draws: %u) ===\n", s_frameDrawIndex);
			fclose(f);
		}
	}

	g_metal->ensureCommandBuffer();
	MTLRenderPassDescriptor * rpd = [MTLRenderPassDescriptor renderPassDescriptor];
	rpd.colorAttachments[0].texture = dstTex;
	rpd.colorAttachments[0].loadAction = MTLLoadActionClear;
	rpd.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
	rpd.colorAttachments[0].storeAction = MTLStoreActionStore;

	id<MTLRenderCommandEncoder> enc = [g_metal->cmdBuffer renderCommandEncoderWithDescriptor:rpd];
	[enc setRenderPipelineState:g_metal->presentPSO];

	MTLViewport vp = { 0.0, 0.0, double(dstTex.width), double(dstTex.height), 0.0, 1.0 };
	[enc setViewport:vp];

	static uint64_t s_presentCount = 0;
	if (s_presentCount < 200) {
		s_presentCount++;
		static FILE * s_bootLog = fopen("/tmp/gliden64_boot.log", "a");
		if (s_bootLog) {
			fprintf(s_bootLog, "PRESENT #%llu: srcTex=(%lux%lu) dstTex=(%lux%lu)\n",
				s_presentCount, (unsigned long)srcTex.width, (unsigned long)srcTex.height,
				(unsigned long)dstTex.width, (unsigned long)dstTex.height);
			fflush(s_bootLog);
		}
	}

	MetalUniforms presentU{};
	presentU.uIsRect = 2;
	presentU.uFlipY = 0;
	presentU.uClipRatio = 1.0f;
	presentU.uShaderMode = int32_t(MetalShaderMode::TexrectDownscaleCopy);

	// In Metal defaultFramebuffer (srcTex), row 0 is at the top (t0 = 0.0) and row H is at the bottom (t0 = 1.0).
	// OpenEmu FilterChain renders with top-of-screen (y=+1) sampling texCoord.y=1.0 and bottom-of-screen (y=-1) sampling texCoord.y=0.0.
	// Therefore, dstTex must receive t0=1.0 at y=+1.0 and t0=0.0 at y=-1.0 to display 100% upright.
	MetalVertex quad[4] = {};
	quad[0].x = -1.0f; quad[0].y =  1.0f; quad[0].z = 0.0f; quad[0].w = 1.0f; quad[0].s0 = 0.0f; quad[0].t0 = 1.0f; quad[0].isRect = 1.0f;
	quad[1].x =  1.0f; quad[1].y =  1.0f; quad[1].z = 0.0f; quad[1].w = 1.0f; quad[1].s0 = 1.0f; quad[1].t0 = 1.0f; quad[1].isRect = 1.0f;
	quad[2].x = -1.0f; quad[2].y = -1.0f; quad[2].z = 0.0f; quad[2].w = 1.0f; quad[2].s0 = 0.0f; quad[2].t0 = 0.0f; quad[2].isRect = 1.0f;
	quad[3].x =  1.0f; quad[3].y = -1.0f; quad[3].z = 0.0f; quad[3].w = 1.0f; quad[3].s0 = 1.0f; quad[3].t0 = 0.0f; quad[3].isRect = 1.0f;

	[enc setVertexBytes:quad length:sizeof(quad) atIndex:0];
	[enc setVertexBytes:&presentU length:sizeof(presentU) atIndex:1];
	[enc setFragmentBytes:&presentU length:sizeof(presentU) atIndex:1];
	[enc setFragmentTexture:srcTex atIndex:0];
	[enc setFragmentTexture:g_metal->dummyFloatTex atIndex:1];
	[enc setFragmentTexture:g_metal->dummyFloatTex atIndex:2];
	[enc setFragmentTexture:g_metal->dummyFloatTex atIndex:3];
	[enc setFragmentTexture:g_metal->dummyUintTex atIndex:4];
	[enc setFragmentTexture:g_metal->dummyUintTex atIndex:5];
	[enc setFragmentSamplerState:g_metal->presentSampler atIndex:0];
	[enc setFragmentSamplerState:g_metal->presentSampler atIndex:1];

	[enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
	[enc endEncoding];

	g_metal->flushAndWait();
}

} // namespace metal
