// VecXGL 1.2 (SDL/Win32)
// 
// TGA - loading code
// Can load 24-bit or 32-bit RLE compressed or uncompressed images
//
// Most of this code from NeHe example.
// RLE-decompressing portion by James Higgs 2007
//

#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include "overlay.h"

extern TextureImage g_overlay;										// Storage For One Texture

// Load TGA for texture (decodes into 32-bit RGBA8 in g_overlay.imageData)
int LoadTGA (char *filename)			// Loads A TGA File Into Memory
{
	uint8_t		header[18];									// TGA Header
	uint8_t		tgaType;									// 2 = uncompr RGB, 10 = compr RGB
	uint32_t	bytesPerPixel;								// Holds Number Of Bytes Per Pixel Used In The TGA File
	uint32_t	pixelCount;
	uint32_t	rgbaSize;
	uint32_t	i;
	uint32_t	pixelIdx = 0;
	unsigned char value[4];

	FILE *file = fopen(filename, "rb");						// Open The TGA File

	if ( file==NULL )
		return 0;
	
	if ( fread(header,1,sizeof(header),file)!=sizeof(header) )
	{
		fclose(file);										// If Anything Failed, Close The File
		return 0;											// Return False
	}
    
	tgaType = header[2];
	if (tgaType != 2 && tgaType != 10)
	{
		fclose(file);
		return 0;
	}

	g_overlay.width  = header[12] + 256 * header[13];			// Determine The TGA Width	(highbyte*256+lowbyte)
	g_overlay.height = header[14] + 256 * header[15];			// Determine The TGA Height	(highbyte*256+lowbyte)
    
 	if(	g_overlay.width	<=0	||								// Is The Width Less Than Or Equal To Zero
		g_overlay.height	<=0	||								// Is The Height Less Than Or Equal To Zero
		(header[16]!=24 && header[16]!=32))					// Is The TGA 24 or 32 Bit?
	{
		g_overlay.width = 0;
		g_overlay.height = 0;
		fclose(file);										// If Anything Failed, Close The File
		return 0;										// Return False
	}

	g_overlay.bpp	= 32;									// Output is always 32-bit RGBA8 for Metal
	bytesPerPixel	= header[16] / 8;						// Source bytes per pixel (3 or 4)
	pixelCount		= g_overlay.width * g_overlay.height;
	rgbaSize		= pixelCount * 4;
	g_overlay.upsideDown = (header[17] & 0x20) ? 0 : 1;		// If TGA origin is bottom-left

	if (g_overlay.imageData != NULL) {
		free(g_overlay.imageData);
		g_overlay.imageData = NULL;
	}

	g_overlay.imageData = (uint8_t *)malloc(rgbaSize);
	if (g_overlay.imageData == NULL) {
		g_overlay.width = 0;
		g_overlay.height = 0;
		fclose(file);
		return 0;
	}

	if ( 2 == tgaType )
	{
		// uncompressed RGB (24 or 32-bit)
		uint32_t rawSize = pixelCount * bytesPerPixel;
		uint8_t *rawData = (uint8_t *)malloc(rawSize);
		if (rawData == NULL || fread(rawData, 1, rawSize, file) != rawSize)
		{
			if (rawData != NULL)
				free(rawData);
			free(g_overlay.imageData);
			g_overlay.imageData = NULL;
			g_overlay.width = 0;
			g_overlay.height = 0;
			fclose(file);
			return 0;
		}

		for (i = 0; i < pixelCount; i++)
		{
			uint8_t *src = &rawData[i * bytesPerPixel];
			uint8_t *dst = &g_overlay.imageData[i * 4];
			dst[0] = src[2]; // R
			dst[1] = src[1]; // G
			dst[2] = src[0]; // B
			dst[3] = (bytesPerPixel == 4) ? src[3] : 255; // A
		}
		free(rawData);
	}
	else if (10 == tgaType)
	{
		// RLE compressed RGB (24 or 32-bit)
		pixelIdx = 0;
		while (pixelIdx < pixelCount)
		{
			// read packet header
			unsigned char ph;
			if (fread(&ph, 1, 1, file) != 1)
			{
				free(g_overlay.imageData);
				g_overlay.imageData = NULL;
				g_overlay.width = 0;
				g_overlay.height = 0;
				fclose(file);
				return 0;
			}
			// packet type
			if (ph & 0x80)
			{
				// run-length packet
				unsigned int len = (ph & 0x7F) + 1;
				if (fread(value, 1, bytesPerPixel, file) != bytesPerPixel)
					break;
				for (i = 0; i < len && pixelIdx < pixelCount; i++, pixelIdx++)
				{
					uint8_t *dst = &g_overlay.imageData[pixelIdx * 4];
					dst[0] = value[2];
					dst[1] = value[1];
					dst[2] = value[0];
					dst[3] = (bytesPerPixel == 4) ? value[3] : 255;
				}
			}
			else
			{
				// "raw" packet
				unsigned int len = (ph & 0x7F) + 1;
				for (i = 0; i < len && pixelIdx < pixelCount; i++, pixelIdx++)
				{
					if (fread(value, 1, bytesPerPixel, file) != bytesPerPixel)
						break;
					uint8_t *dst = &g_overlay.imageData[pixelIdx * 4];
					dst[0] = value[2];
					dst[1] = value[1];
					dst[2] = value[0];
					dst[3] = (bytesPerPixel == 4) ? value[3] : 255;
				}
			}
		}
	}

	fclose (file);											// Close The File
	return 1;											// Texture Decoding Went Ok, Return True
}
