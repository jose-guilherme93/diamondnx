// TexDemo -- uma textura DDS real do Fallout 4 (BC1/BC3) no deko3d.
//
// Base: build-local/switch/poc (inicializacao de deko3d, swapchain,
// command lists, input) e o padrao de Example04_TexturedCube.cpp
// (imagem, sampler, descriptor sets, shader com textura).
//
// O app carrega UMA textura DDS real do Fallout 4 (dxgi 71 -> BC1,
// dxgi 77 -> BC3 no mapeamento do task), cria um DkImage no formato BCn
// correspondente, cria um sampler, um image descriptor set e um sampler
// descriptor set, compila os shaders com uam (romfs) e desenha um quad
// texturizado. Se a textura nao puder ser carregada, cai para um quad de
// cor solida (ui_vsh/ui_fsh).
//
// Log: sdmc:/switch/f4data/texdemo.log (no Switch); "texdemo.log" no host.

#include <switch.h>
#include <sys/stat.h>
#include <deko3d.h>

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdarg>

namespace {

constexpr unsigned FB_NUM = 2;

constexpr uint32_t CODE_MEM_SIZE = 64 * 1024;
constexpr uint32_t CMD_MEM_SIZE = 64 * 1024;
constexpr uint32_t VTX_MEM_SIZE = 4 * 1024 * 1024;
constexpr uint32_t DESC_SET_BYTES = 4096;  // memblock size must be page-aligned (256 failed in dkMemBlockCreate)

// ---------------------------------------------------------------------------
// DDS header (convencao do projeto: tools-local/censo_assets.py parse_dds)
//   offset 0:  "DDS "
//   offset 4:  dwSize (124)
//   offset 12: dwHeight
//   offset 16: dwWidth
//   offset 28: dwMipMapCount
//   offset 128: dxgi (extensao DX10)
// ---------------------------------------------------------------------------

struct DdsInfo {
    uint32_t width, height, mips;
    int dxgi;
};

bool parseDdsHeader(const uint8_t* buf, size_t len, DdsInfo& out)
{
    if (len < 148 || buf[0] != 'D' || buf[1] != 'D' || buf[2] != 'S' || buf[3] != ' ')
        return false;
    uint32_t dwSize;
    std::memcpy(&dwSize, buf + 4, 4);
    if (dwSize != 124)
        return false;
    std::memcpy(&out.height, buf + 12, 4);
    std::memcpy(&out.width, buf + 16, 4);
    std::memcpy(&out.mips, buf + 28, 4);
    if (out.mips == 0)
        out.mips = 1;
    if (out.width == 0 || out.height == 0)
        return false;
    int dxgi = -1;
    std::memcpy(&dxgi, buf + 128, 4);
    out.dxgi = dxgi;
    return true;
}

// Mapeamento dxgi -> DkImageFormat (task tex-real):
//   71/72 -> BC1, 77/78 -> BC3, 80/81 -> BC4, 83 -> BC5, 98/99 -> BC7
DkImageFormat dxgiToDkImageFormat(int dxgi)
{
    switch (dxgi) {
    case 71:
    case 72:
        return DkImageFormat_RGB_BC1;
    case 77:
    case 78:
        return DkImageFormat_RGBA_BC3;
    case 80:
    case 81:
        return DkImageFormat_R_BC4_Unorm;
    case 83:
        return DkImageFormat_RG_BC5_Unorm;
    case 98:
    case 99:
        return DkImageFormat_RGBA_BC7_Unorm;
    default:
        return DkImageFormat_None;
    }
}

// ---------------------------------------------------------------------------
// Logging
// ---------------------------------------------------------------------------

FILE* g_log = nullptr;

void logInit()
{
#ifdef __SWITCH__
    g_log = std::fopen("sdmc:/switch/f4data/texdemo.log", "w");
#else
    g_log = std::fopen("texdemo.log", "w");
#endif
}

void logLine(const char* fmt, ...)
{
    if (!g_log)
        return;
    va_list ap;
    va_start(ap, fmt);
    std::vfprintf(g_log, fmt, ap);
    va_end(ap);
    std::fputc('\n', g_log);
    std::fflush(g_log);
}

// ---------------------------------------------------------------------------
// Caminhos
// ---------------------------------------------------------------------------

const char* texturePath()
{
#ifdef __SWITCH__
    return "sdmc:/switch/f4data/texdemo.dds";
#else
    const char* env = std::getenv("TEXDATA");
    if (env && *env)
        return env;
    return "sample/PipBoy01_Black.dds";
#endif
}

// ---------------------------------------------------------------------------
// Geometria
// ---------------------------------------------------------------------------

// Vertice do quad texturizado: posicao (clip space) + texcoord.
struct TexVertex {
    float pos[3];
    float tex[2];
};

// Vertice de fallback: posicao (clip space) + cor.
struct ColorVertex {
    float pos[3];
    float color[4];
};

// Quad em clip space (NDC), dois triangulos.
inline void makeTexQuad(TexVertex* v)
{
    // Dois triangulos (6 vertices), textura em pe: topo da imagem em UV y=0.
    v[0] = {{-1.0f, -1.0f, 0.0f}, {0.0f, 1.0f}};
    v[1] = {{ 1.0f, -1.0f, 0.0f}, {1.0f, 1.0f}};
    v[2] = {{ 1.0f,  1.0f, 0.0f}, {1.0f, 0.0f}};
    v[3] = {{-1.0f, -1.0f, 0.0f}, {0.0f, 1.0f}};
    v[4] = {{ 1.0f,  1.0f, 0.0f}, {1.0f, 0.0f}};
    v[5] = {{-1.0f,  1.0f, 0.0f}, {0.0f, 0.0f}};
}

inline void makeColorQuad(ColorVertex* v)
{
    v[0] = {{-1.0f, -1.0f, 0.0f}, {1.0f, 0.0f, 0.0f, 1.0f}};
    v[1] = {{ 1.0f, -1.0f, 0.0f}, {1.0f, 0.0f, 0.0f, 1.0f}};
    v[2] = {{ 1.0f,  1.0f, 0.0f}, {1.0f, 0.0f, 0.0f, 1.0f}};
    v[3] = {{-1.0f, -1.0f, 0.0f}, {1.0f, 0.0f, 0.0f, 1.0f}};
    v[4] = {{ 1.0f,  1.0f, 0.0f}, {1.0f, 0.0f, 0.0f, 1.0f}};
    v[5] = {{-1.0f,  1.0f, 0.0f}, {1.0f, 0.0f, 0.0f, 1.0f}};
}

// ---------------------------------------------------------------------------
// Estado global do app
// ---------------------------------------------------------------------------

DkDevice g_device;
DkQueue g_queue;
DkSwapchain g_swapchain;

DkMemBlock g_fbMemBlock;
DkImage g_framebuffers[FB_NUM];
DkCmdList g_fbCmds[FB_NUM];

DkMemBlock g_codeMemBlock;
DkShader g_vshTex, g_fshTex;   // shaders do quad texturizado (uam)
DkShader g_vshCol, g_fshCol;  // shaders do fallback (cor solida)

DkMemBlock g_vtxMemBlock;
uint32_t g_vtxCount = 0;

DkMemBlock g_cmdMemBlock;
DkCmdBuf g_cmdbuf;

bool g_useTexture = true;

// Textura carregada
bool g_texValid = false;
DkImage g_texImage;
DkMemBlock g_texMemBlock;
DkMemBlock g_texStageMemBlock;
uint32_t g_texWidth = 0, g_texHeight = 0;
DkSampler g_sampler;
DkSamplerDescriptor g_samplerDescriptor;
DkMemBlock g_imgDescSetMem;
DkMemBlock g_sampDescSetMem;
DkImageDescriptor g_imgDescriptor;
DkGpuAddr g_imgDescSetAddr = 0;
DkGpuAddr g_sampDescSetAddr = 0;

DkCmdList g_renderCmd = 0;

// ---------------------------------------------------------------------------
// Shader loading (mesmo padrão do poc)
// ---------------------------------------------------------------------------

void loadShader(DkShader* shader, const char* path, uint32_t* codeOffset)
{
    FILE* f = std::fopen(path, "rb");
    if (!f) {
        char msg[160];
        std::snprintf(msg, sizeof(msg), "texdemo: missing shader %s", path);
        logLine("%s", msg);
        return;
    }
    std::fseek(f, 0, SEEK_END);
    uint32_t size = uint32_t(std::ftell(f));
    std::rewind(f);

    uint32_t offset = *codeOffset;
    *codeOffset += (size + DK_SHADER_CODE_ALIGNMENT - 1) &
                   ~(DK_SHADER_CODE_ALIGNMENT - 1);

    std::fread(static_cast<uint8_t*>(dkMemBlockGetCpuAddr(g_codeMemBlock)) +
                   offset,
               size, 1, f);
    std::fclose(f);

    DkShaderMaker maker;
    dkShaderMakerDefaults(&maker, g_codeMemBlock, offset);
    dkShaderInitialize(shader, &maker);
}

// ---------------------------------------------------------------------------
// Textura
// ---------------------------------------------------------------------------

bool loadTexture()
{
    const char* path = texturePath();
    FILE* f = std::fopen(path, "rb");
    if (!f) {
        logLine("texdemo: NAO foi possivel abrir %s", path);
        return false;
    }
    std::fseek(f, 0, SEEK_END);
    uint32_t size = uint32_t(std::ftell(f));
    std::rewind(f);
    uint8_t* buf = new uint8_t[size];
    if (std::fread(buf, 1, size, f) != size) {
        logLine("texdemo: leitura curta de %s", path);
        delete[] buf;
        std::fclose(f);
        return false;
    }
    std::fclose(f);

    DdsInfo info;
    if (!parseDdsHeader(buf, size, info)) {
        logLine("texdemo: cabecalho DDS invalido em %s", path);
        delete[] buf;
        return false;
    }
    DkImageFormat fmt = dxgiToDkImageFormat(info.dxgi);
    if (fmt == DkImageFormat_None) {
        logLine("texdemo: dxgi=%d (0x%x) sem mapeamento BCn no task",
                info.dxgi, info.dxgi & 0xFF);
        delete[] buf;
        return false;
    }

    // Base mip 0 em BCn: blocos 4x4.
    uint32_t block_bytes = 16;   // BC3/BC5/BC7
    if (info.dxgi == 71 || info.dxgi == 72 || info.dxgi == 80 || info.dxgi == 81)
        block_bytes = 8;         // BC1/BC4
    uint64_t blocks = (uint64_t)((info.width + 3) / 4) * ((info.height + 3) / 4);
    uint64_t payload = blocks * block_bytes;
    if ((uint64_t)size < 148 + payload) {
        logLine("texdemo: arquivo %s (%u B) menor que o payload BCn (%llu B)",
                path, size, (unsigned long long)payload);
        delete[] buf;
        return false;
    }

    DkImageLayoutMaker layoutMaker;
    dkImageLayoutMakerDefaults(&layoutMaker, g_device);
    layoutMaker.format = fmt;
    layoutMaker.dimensions[0] = info.width;
    layoutMaker.dimensions[1] = info.height;
    layoutMaker.dimensions[2] = 1;
    layoutMaker.mipLevels = 1;

    DkImageLayout layout;
    dkImageLayoutInitialize(&layout, &layoutMaker);
    uint64_t imgSize = dkImageLayoutGetSize(&layout);

    DkMemBlockMaker memMaker;
    dkMemBlockMakerDefaults(&memMaker, g_device, (uint32_t)imgSize);
    memMaker.flags = DkMemBlockFlags_GpuCached | DkMemBlockFlags_Image;
    g_texMemBlock = dkMemBlockCreate(&memMaker);
    dkImageInitialize(&g_texImage, &layout, g_texMemBlock, 0);

    // Staging linear com o payload BCn (mip 0). O upload vira copy command.
    dkMemBlockMakerDefaults(&memMaker, g_device, (uint32_t)((payload + 0xff) & ~0xffull));
    memMaker.flags = DkMemBlockFlags_CpuUncached | DkMemBlockFlags_GpuCached;
    g_texStageMemBlock = dkMemBlockCreate(&memMaker);
    std::memcpy(dkMemBlockGetCpuAddr(g_texStageMemBlock), buf + 148, (size_t)payload);

    g_texWidth = info.width;
    g_texHeight = info.height;
    g_texValid = true;
    logLine("texdemo: textura %s dxgi=%d %ux%u payload=%llu img=%llu",
            path, info.dxgi, info.width, info.height,
            (unsigned long long)payload, (unsigned long long)imgSize);
    delete[] buf;
    return true;
}

// Cria sampler, image descriptor set e sampler descriptor set
// (padrao do Example04_TexturedCube.cpp).
bool initTextureState()
{
    if (!g_texValid)
        return false;

    // Sampler (filtros lineares, clamp to edge).
    DkSampler sampler;
    dkSamplerDefaults(&sampler);
    sampler.minFilter = DkFilter_Linear;
    sampler.magFilter = DkFilter_Linear;
    sampler.mipFilter = DkMipFilter_Linear;
    sampler.wrapMode[0] = DkWrapMode_ClampToEdge;
    sampler.wrapMode[1] = DkWrapMode_ClampToEdge;
    sampler.wrapMode[2] = DkWrapMode_ClampToEdge;
    g_sampler = sampler;

    DkSamplerDescriptor samplerDescriptor;
    dkSamplerDescriptorInitialize(&samplerDescriptor, &g_sampler);
    g_samplerDescriptor = samplerDescriptor;

    // Image descriptor (para o image da textura).
    DkImageView texView;
    dkImageViewDefaults(&texView, &g_texImage);
    DkImageDescriptor imageDescriptor;
    dkImageDescriptorInitialize(&imageDescriptor, &texView, false, false);
    g_imgDescriptor = imageDescriptor;

    // Bloqueio de memoria para o image descriptor set.
    DkMemBlockMaker descMemMaker;
    dkMemBlockMakerDefaults(&descMemMaker, g_device, DESC_SET_BYTES);
    descMemMaker.flags = DkMemBlockFlags_CpuUncached | DkMemBlockFlags_GpuCached;
    g_imgDescSetMem = dkMemBlockCreate(&descMemMaker);
    std::memcpy(static_cast<uint8_t*>(dkMemBlockGetCpuAddr(g_imgDescSetMem)),
                 &g_imgDescriptor, sizeof(g_imgDescriptor));
    g_imgDescSetAddr = dkMemBlockGetGpuAddr(g_imgDescSetMem);

    // Bloqueio de memoria para o sampler descriptor set.
    DkMemBlockMaker sampDescMemMaker;
    dkMemBlockMakerDefaults(&sampDescMemMaker, g_device, DESC_SET_BYTES);
    sampDescMemMaker.flags = DkMemBlockFlags_CpuUncached | DkMemBlockFlags_GpuCached;
    g_sampDescSetMem = dkMemBlockCreate(&sampDescMemMaker);
    std::memcpy(static_cast<uint8_t*>(dkMemBlockGetCpuAddr(g_sampDescSetMem)),
                 &g_samplerDescriptor, sizeof(g_samplerDescriptor));
    g_sampDescSetAddr = dkMemBlockGetGpuAddr(g_sampDescSetMem);

    logLine("texdemo: sampler + image descriptor set + sampler descriptor set criados");
    return true;
}

// ---------------------------------------------------------------------------
// Inicializacao
// ---------------------------------------------------------------------------

void graphicsInitialize()
{
    DkDeviceMaker deviceMaker;
    dkDeviceMakerDefaults(&deviceMaker);
    g_device = dkDeviceCreate(&deviceMaker);

    // Framebuffer images.
    DkImageLayoutMaker imageLayoutMaker;
    dkImageLayoutMakerDefaults(&imageLayoutMaker, g_device);
    imageLayoutMaker.flags = DkImageFlags_UsageRender |
                             DkImageFlags_UsagePresent |
                             DkImageFlags_HwCompression;
    imageLayoutMaker.format = DkImageFormat_RGBA8_Unorm;
    imageLayoutMaker.dimensions[0] = 1280;
    imageLayoutMaker.dimensions[1] = 720;

    DkImageLayout fbLayout;
    dkImageLayoutInitialize(&fbLayout, &imageLayoutMaker);
    uint64_t fbSize = dkImageLayoutGetSize(&fbLayout);
    uint32_t fbAlign = dkImageLayoutGetAlignment(&fbLayout);
    fbSize = (fbSize + fbAlign - 1) & ~(fbAlign - 1);

    DkMemBlockMaker memMaker;
    dkMemBlockMakerDefaults(&memMaker, g_device, (uint32_t)(fbSize * FB_NUM));
    memMaker.flags = DkMemBlockFlags_GpuCached | DkMemBlockFlags_Image;
    g_fbMemBlock = dkMemBlockCreate(&memMaker);

    DkImage const* swapImages[FB_NUM];
    for (unsigned i = 0; i < FB_NUM; ++i) {
        dkImageInitialize(&g_framebuffers[i], &fbLayout, g_fbMemBlock,
                          i * fbSize);
        swapImages[i] = &g_framebuffers[i];
    }

    DkSwapchainMaker swapMaker;
    dkSwapchainMakerDefaults(&swapMaker, g_device, nwindowGetDefault(),
                             swapImages, FB_NUM);
    g_swapchain = dkSwapchainCreate(&swapMaker);

    // Shader code memory.
    dkMemBlockMakerDefaults(&memMaker, g_device, CODE_MEM_SIZE);
    memMaker.flags = DkMemBlockFlags_CpuUncached |
                     DkMemBlockFlags_GpuCached |
                     DkMemBlockFlags_Code;
    g_codeMemBlock = dkMemBlockCreate(&memMaker);

    uint32_t codeOffset = 0;
    loadShader(&g_vshTex, "romfs:/shaders/tex_vsh.dksh", &codeOffset);
    loadShader(&g_fshTex, "romfs:/shaders/tex_fsh.dksh", &codeOffset);
    loadShader(&g_vshCol, "romfs:/shaders/ui_vsh.dksh", &codeOffset);
    loadShader(&g_fshCol, "romfs:/shaders/ui_fsh.dksh", &codeOffset);

    // Vertex memory.
    dkMemBlockMakerDefaults(&memMaker, g_device, VTX_MEM_SIZE);
    memMaker.flags = DkMemBlockFlags_CpuUncached | DkMemBlockFlags_GpuCached;
    g_vtxMemBlock = dkMemBlockCreate(&memMaker);

    // Command buffer memory.
    dkMemBlockMakerDefaults(&memMaker, g_device, CMD_MEM_SIZE);
    memMaker.flags = DkMemBlockFlags_CpuUncached | DkMemBlockFlags_GpuCached;
    g_cmdMemBlock = dkMemBlockCreate(&memMaker);

    // Per-framebuffer command lists that bind the acquired image.
    DkCmdBufMaker cmdMaker;
    dkCmdBufMakerDefaults(&cmdMaker, g_device);
    g_cmdbuf = dkCmdBufCreate(&cmdMaker);
    dkCmdBufAddMemory(g_cmdbuf, g_cmdMemBlock, 0, CMD_MEM_SIZE);

    for (unsigned i = 0; i < FB_NUM; ++i) {
        DkImageView view;
        dkImageViewDefaults(&view, &g_framebuffers[i]);
        dkCmdBufBindRenderTarget(g_cmdbuf, &view, nullptr);
        g_fbCmds[i] = dkCmdBufFinishList(g_cmdbuf);
    }

    // Render queue.
    DkQueueMaker queueMaker;
    dkQueueMakerDefaults(&queueMaker, g_device);
    queueMaker.flags = DkQueueFlags_Graphics;
    g_queue = dkQueueCreate(&queueMaker);
}

void graphicsExit()
{
    dkQueueWaitIdle(g_queue);
    dkQueueDestroy(g_queue);
    dkCmdBufDestroy(g_cmdbuf);
    dkMemBlockDestroy(g_cmdMemBlock);
    dkMemBlockDestroy(g_vtxMemBlock);
    dkMemBlockDestroy(g_codeMemBlock);
    dkSwapchainDestroy(g_swapchain);
    dkMemBlockDestroy(g_fbMemBlock);
    dkDeviceDestroy(g_device);
}

// ---------------------------------------------------------------------------
// Recording do quad (texturizado ou cor solida)
// ---------------------------------------------------------------------------

void recordQuad()
{
    DkViewport viewport = {0.0f, 0.0f, 1280.0f, 720.0f, 0.0f, 1.0f};
    DkScissor scissor = {0, 0, 1280, 720};
    DkRasterizerState rasterizer;
    DkColorState colorState;
    DkColorWriteState colorWrite;
    dkRasterizerStateDefaults(&rasterizer);
    // O deko3d default culls back faces (CCW = front); o quad NDC e
    // misto, entao desligar o cull para garantir o desenho.
    rasterizer.cullMode = DkFace_None;
    dkColorStateDefaults(&colorState);
    dkColorWriteStateDefaults(&colorWrite);

    if (g_useTexture) {
        // Upload da base mip da textura BCn (linear -> layout deko3d).
        DkImageView texView;
        dkImageViewDefaults(&texView, &g_texImage);
        DkCopyBuf copySrc = { dkMemBlockGetGpuAddr(g_texStageMemBlock), 0, 0 };
        DkImageRect copyRect = { 0, 0, 0, g_texWidth, g_texHeight, 1 };
        dkCmdBufCopyBufferToImage(g_cmdbuf, &copySrc, &texView, &copyRect, 0);

        DkVtxAttribState attribs[] = {
            {0, 0, offsetof(TexVertex, pos), DkVtxAttribSize_3x32,
             DkVtxAttribType_Float, 0},
            {0, 0, offsetof(TexVertex, tex), DkVtxAttribSize_2x32,
             DkVtxAttribType_Float, 0},
        };
        DkVtxBufferState bufferStates[] = {{sizeof(TexVertex), 0}};
        DkShader const* shaders[] = {&g_vshTex, &g_fshTex};

        dkCmdBufSetViewports(g_cmdbuf, 0, &viewport, 1);
        dkCmdBufSetScissors(g_cmdbuf, 0, &scissor, 1);
        dkCmdBufClearColorFloat(g_cmdbuf, 0, DkColorMask_RGBA,
                                0.0f, 0.0f, 0.0f, 1.0f);
        dkCmdBufBindShaders(g_cmdbuf, DkStageFlag_GraphicsMask, shaders, 2);
        dkCmdBufBindRasterizerState(g_cmdbuf, &rasterizer);
        dkCmdBufBindColorState(g_cmdbuf, &colorState);
        dkCmdBufBindColorWriteState(g_cmdbuf, &colorWrite);
        dkCmdBufBindVtxBuffer(g_cmdbuf, 0,
                              dkMemBlockGetGpuAddr(g_vtxMemBlock),
                              VTX_MEM_SIZE);
        dkCmdBufBindVtxAttribState(g_cmdbuf, attribs, 2);
        dkCmdBufBindVtxBufferState(g_cmdbuf, bufferStates, 1);
        // image descriptor set + sampler descriptor set (textura)
        dkCmdBufBindImageDescriptorSet(g_cmdbuf, g_imgDescSetAddr, 1);
        dkCmdBufBindSamplerDescriptorSet(g_cmdbuf, g_sampDescSetAddr, 1);
        dkCmdBufDraw(g_cmdbuf, DkPrimitive_Triangles, g_vtxCount, 1, 0, 0);
    } else {
        DkVtxAttribState attribs[] = {
            {0, 0, offsetof(ColorVertex, pos), DkVtxAttribSize_3x32,
             DkVtxAttribType_Float, 0},
            {0, 0, offsetof(ColorVertex, color), DkVtxAttribSize_4x32,
             DkVtxAttribType_Float, 0},
        };
        DkVtxBufferState bufferStates[] = {{sizeof(ColorVertex), 0}};
        DkShader const* shaders[] = {&g_vshCol, &g_fshCol};

        dkCmdBufSetViewports(g_cmdbuf, 0, &viewport, 1);
        dkCmdBufSetScissors(g_cmdbuf, 0, &scissor, 1);
        dkCmdBufClearColorFloat(g_cmdbuf, 0, DkColorMask_RGBA,
                                0.0f, 0.0f, 0.0f, 1.0f);
        dkCmdBufBindShaders(g_cmdbuf, DkStageFlag_GraphicsMask, shaders, 2);
        dkCmdBufBindRasterizerState(g_cmdbuf, &rasterizer);
        dkCmdBufBindColorState(g_cmdbuf, &colorState);
        dkCmdBufBindColorWriteState(g_cmdbuf, &colorWrite);
        dkCmdBufBindVtxBuffer(g_cmdbuf, 0,
                              dkMemBlockGetGpuAddr(g_vtxMemBlock),
                              VTX_MEM_SIZE);
        dkCmdBufBindVtxAttribState(g_cmdbuf, attribs, 2);
        dkCmdBufBindVtxBufferState(g_cmdbuf, bufferStates, 1);
        dkCmdBufDraw(g_cmdbuf, DkPrimitive_Triangles, g_vtxCount, 1, 0, 0);
    }
    g_renderCmd = dkCmdBufFinishList(g_cmdbuf);
}


}  // namespace

int main(int argc, char** argv)
{
    (void)argc;
    (void)argv;

#ifdef __SWITCH__
    mkdir("sdmc:/switch/f4data", 0777);
#endif
    logInit();
    logLine("texdemo: start");
#ifdef __SWITCH__
    romfsInit();
#endif

    graphicsInitialize();
    logLine("texdemo: gfx init ok");

    g_useTexture = loadTexture() && initTextureState();
    if (!g_useTexture)
        logLine("texdemo: fallback cor solida");

    uint8_t* vtx = static_cast<uint8_t*>(dkMemBlockGetCpuAddr(g_vtxMemBlock));
    if (g_useTexture) {
        makeTexQuad(reinterpret_cast<TexVertex*>(vtx));
        g_vtxCount = 6;
    } else {
        makeColorQuad(reinterpret_cast<ColorVertex*>(vtx));
        g_vtxCount = 6;
    }

    recordQuad();
    logLine("texdemo: render list recorded (useTexture=%d)", g_useTexture);

    logLine("texdemo: pad init");
    padConfigureInput(1, HidNpadStyleSet_NpadStandard);
    PadState pad;
    padInitializeDefault(&pad);
    logLine("texdemo: pad ok, entering loop");

    int frames = 0;
    while (appletMainLoop()) {
        if (frames == 0) logLine("texdemo: loop iter 0, acquiring");
        padUpdate(&pad);
        uint64_t down = padGetButtonsDown(&pad);
        if (down & HidNpadButton_Plus)
            break;
        int slot = dkQueueAcquireImage(g_queue, g_swapchain);
        if (frames == 0) logLine("texdemo: acquired slot=%d", slot);
        dkQueueSubmitCommands(g_queue, g_fbCmds[slot]);
        if (frames == 0) logLine("texdemo: submitted fb list");
        dkQueueSubmitCommands(g_queue, g_renderCmd);
        if (frames == 0) logLine("texdemo: submitted render list");
        dkQueuePresentImage(g_queue, g_swapchain, slot);
        if (frames == 0) logLine("texdemo: first frame presented (slot=%d)", slot);
        ++frames;
    }
    logLine("texdemo: loop exit frames=%d", frames);

    graphicsExit();
#ifdef __SWITCH__
    romfsExit();
#endif
    logLine("texdemo: exit ok");
    if (g_log) std::fclose(g_log);
    return 0;
}
