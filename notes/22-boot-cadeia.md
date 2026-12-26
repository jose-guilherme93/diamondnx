# 22 - Cadeia de boot headless (WinMain -> init -> loop)
Data: 2026-12-24. Analise estatica, sem compilar; `f4_decomp/`/`megaton/` intocados, sem USB/MTP. Legenda: `S<id>` = `src/f4staging/f4blk_<id>.cpp`, `G<id>` = `src/f4global/f4g_<id>.cpp`; nomes/simbolos de `f4_decomp/build/units/*.json`.
## 1. Entrada CRT -> WinMain -> init -> loop
- PE Entry `0x142937000` (`S142930000_7_o2`, `FUN_142937000`) -> `FUN_142937d7c` (init baixo nível CRT) -> `FUN_142937014` (`S142930000_7_f5`, `__tmainCRTStartup`): `_initterm_e(DAT_142c48858, DAT_142c48880)` -> `_initterm(DAT_142c18670, DAT_142c48850)` -> `WinMain` `0x140d35930` (símbolo no symbols map de `units/016.json`).
- `FUN_140d35930` (`S140d30000_5_o2:476`): `DAT_145aa4290=hInstance`, `DAT_145aa4298=cmdLine/value2`; se `FUN_140d360a0()!=0` chama `FUN_140d36d50()` (`S140d30000_6_o2:721`, loop) e `FUN_140d36e50()` (`Main::Shutdown`, `S140d30000_6_f4_mbstarray:316`); retorna 0.
- `FUN_140d360a0` (`S140d30000_6_o2:376-689`) tem **126 chamadas de topo** (ordem abaixo) + imports diretos `CoInitialize`, `FindWindowA`/`SetForegroundWindow`, `SetUnhandledExceptionFilter`, `__time64`, `strcpy_s`/`strcat_s`/`strlen`; `FindWindowA != 0` faz `return false` (guarda de instância única).
## 2. Ordem topo de FUN_140d360a0 (linha, endereço, unidade-fonte, subsistema)
  1. L381 0x140d3ec60 S140d30000_e_o2 — prepara caminhos/INI (FormatTextBuffer)
  2. L392 0x1401cea50 S1401c0000_e_o2 — UserIdentityCache::Init: GetUserNameA/identidade
  3. L393 0x141b1afc0 S141b10000_a_o2 — init de estado global/TLS da MemoryManager
  4. L394 0x141b41a60 S141b40000_1_o2 — callback/override vazio (no-op)
  5. L395 0x140d246c0 S140d20000_4_o2 — monta strings de caminhos/ini de startup
  6. L396 0x141b7cf20 G141b7cf20 — BSResource::InitSDM (arquivos/BA2)
  7. L397 0x141b7d230 S141b70000_d_o2 — contexto de memoria DAT_146a8c9c0 + BSFixedString
  8. L398 0x14082f140 S140820000_f_o2 — LooseAudioRegistrar (audio loose files)
  9. L399 0x1414a69f0 S1414a0000_6_o2 — BShkbHkxDB::InitSDM (DB Havok)
 10. L400 0x141c95d60 S141c90000_5_f4 — BSTextureDB::InitSDM (DB texturas)
 11. L401 0x1401713f0 S140170000_1_o2 — guarda/swap TLS DAT_146a8c9c0
 12. L403 0x1406a2d10 S1406a0000_2_o2 — init de log/estatisticas globais (DAT_145a01710)
 13. L405 0x1401b3ba0 S1401b0000_3_o2 — init de flags/heap global
 14. L408 0x141b10fd0 S141b10000_0_o2 — indirecao/liberacao de singleton
 15. L409 0x141b10d00 S141b10000_0_o2 — init de Integer/contador global
 16. L413 0x140d4bfb0 S140d40000_b_o2 — BGSRangeFormationsSingleton::Create (BGS)
 17. L415 0x1409c2e90 S1409c0000_2_f4 — InitSDM compatibilidade de save GameMovementAgent
 18. L417 0x141b12b10 S141b10000_2_o2 — BSRandom::Init (PRNG/seed)
 19. L418 0x141b3fa00 S141b30000_f_f4 — NiStaticDataManager::Init (Gamebryo)
 20. L419 0x140633270 S140630000_3_f4 — HavokSystem::Init (hkMemoryRouter/fisica)
 21. L423 0x14292c4d0 S142920000_c_o2 — BSSystemUtility::Initialize (paths/versao/SO)
 22. L423 0x1414813f0 S141480000_1_o2 — getter singleton BSSystemUtility
 23. L426 0x140d4d290 S140d40000_d_o2 — init de heap/scrap MemoryManager (DAT_1438cc980)
 24. L427 0x140550400 G140550400 — SettingCollection::ReadSettingsFromFile (INI/registry)
 25. L429 0x140024120 S140020000_4_o2 — init de colecoes INI (DAT_145edb528)
 26. L437 0x14010a0a0 S140100000_a_f4 — init de colecoes de preferencias (DAT_145b5be58)
 27. L444 0x140046d60 S140040000_6_o2 — override trivial false (flag de modo)
 28. L445 0x140046d80 S140040000_6_o2 — override trivial false
 29. L446 0x140046d90 S140040000_6_o2 — override trivial false
 30. L448 0x140d41cb0 S140d40000_1_o2 — init de contador/singleton de estado
 31. L450 0x14292ca40 S142920000_c_o2 — singleton de entrada/janela
 32. L451 0x141b7d100 S141b70000_d_o2 — grava flag DAT_14384767d
 33. L453 0x1401375a0 S140130000_7_o2 — TESModelDB::InitSDM (DB modelos)
 34. L454 0x141c81790 S141c80000_1_o2 — init de arrays globais de strings/IDs
 35. L455 0x14066c5b0 S140660000_c_o2 — BSFaceGenDB::InitSDM (FaceGen)
 36. L457 0x140678580 S140670000_8_f4 — BSFaceGenManager ctor
 37. L459 0x140d56250 S140d50000_6_o2 — callback IsRigidBodyActive (ScenegraphUtils)
 38. L460 0x140d4d320 S140d40000_d_o2 — init de estatisticas/tempo de heap
 39. L465 0x140630bd0 S140630000_0_o2 — FOCollisionListener ctor (colisao)
 40. L469 0x140d45140 S140d40000_5_o2 — ActorEquipManager ctor (equipamento)
 41. L471 0x1400fdfd0 S1400f0000_d_f4 — TES::InitSDM (DB de formas/ESM)
 42. L472 0x14061ad70 S140610000_a_f4 — TESTopic::InitSDM (diálogo)
 43. L473 0x1401d6af0 S1401d0000_6_f4 — LipSynchAnimDB::InitSDM (lip sync)
 44. L474 0x1407cbd30 S1407c0000_b_f4 — BGSTerrainVisibilityDataDB::InitSDM
 45. L476 0x140f02e70 S140f00000_2_o2 — ProcessLists ctor (listas de atores)
 46. L480 0x140e20f40 S140e20000_0_o2 — ActorMediator init
 47. L485 0x140f8cc10 S140f80000_c_o2 — AnimationObjects ctor (animacoes)
 48. L487 0x140d0cbc0 S140d00000_c_o2 — init de registry/callbacks de eventos
 49. L489 0x140d139b0 S140d10000_3_o2 — BGSCreatedObjectManager ctor
 50. L491 0x1406b2eb0 S1406b0000_2_o2 — registro de factories por FixedString
 51. L492 0x140570580 S140570000_0_o2 — getter/init de singleton (DAT_143713f10)
 52. L494 0x140ca2560 S140ca0000_2_o2 — MenuTopicManager ctor (menu)
 53. L497 0x140fdfb40 S140fd0000_f_o2 — VATS ctor
 54. L499 0x1401e8040 S1401e0000_8_f4 — VatsEffectControl::InitSDM
 55. L504 0x140d45280 S140d40000_5_o2 — BGSInventoryInterface ctor (inventario)
 56. L508 0x140fc8fa0 S140fc0000_8_f4 — Projectile::Manager ctor
 57. L512 0x140d4c240 S140d40000_c_o2 — init de lock/estado global
 58. L521 0x140c776f0 S140c70000_7_o2 — NonActorMagicCaster::Manager ctor (magia)
 59. L523 0x1406371f0 S140630000_7_o2 — LoadedAreaBound::InitSDM (area)
 60. L524 0x1427d1f40 S1427d0000_1_o2 — callback BSFlagObject (facts/flags)
 61. L526 0x141b672a0 S141b60000_7_o2 — init de SearchPath/FileFinder (DATA)
 62. L527 0x140d3fd60 S140d30000_f_o2 — SystemUtilityEventNotificationCallback
 63. L529 0x14292c110 S142920000_c_o2 — getter Obj (hook BSSystemUtility)
 64. L529 0x140d400c0 S140d40000_0_o2 — handler de notificacao de evento
 65. L531 0x14292d190 S142920000_d_o2 — getter Hook10 (callbacks)
 66. L535 0x141b48000 S141b40000_8_o2 — init de contexto FileFinder
 67. L538 0x141b4ec90 S141b40000_e_o2 — init de singleton de gerenciamento de arquivos
 68. L542 0x141b4f7d0 S141b40000_f_f4 — FileFinder::_AddPath("DATA") (BA2/ESM)
 69. L545 0x140d42310 S140d40000_2_o2 — **Main_InitRenderer** -> Renderer::Init -> D3D11/DXGI
 70. L546 0x141caedf0 S141ca0000_e_o2 — init de IOManager/fila de E/S
 71. L550 0x140d699b0 S140d60000_9_o2 — Main::InitTextureUpdate (texturas)
 72. L552 0x140d69990 S140d60000_9_o2 — init de flags de atualizacao de texturas
 73. L554 0x140d0cc00 S140d00000_c_o2 — init de registry de comandos/tokens
 74. L555 0x140d0cc80 S140d00000_c_o2 — split de tokens -> registry callback
 75. L558 0x141b7db30 S141b70000_d_o2 — FileFinder lookup "MESHES\DEBRIS\"
 76. L562 0x140d3ef60 S140d30000_e_o2 — init de tempos/flags globais de startup
 77. L564 0x140633440 S140630000_3_o2 — no-op override (Havok)
 78. L565 0x141b25e40 S141b20000_5_o2 — init de spin lock/flag
 79. L566 0x141b26490 S141b20000_6_o2 — flag de vibracao/controle XInput
 80. L571 0x141b20510 S141b20000_0_o2 — BSInputEnableManager ctor (entrada)
 81. L574 0x141b27830 S141b20000_7_o2 — ControlMap ctor (mapeamento de teclas)
 82. L579 0x140d35c10 S140d30000_5_f4 — Main ctor (appMain, HWND/HINSTANCE)
 83. L584 0x141b50720 S141b50000_0_o2 — registra callback de job (FUN_140633590)
 84. L584 0x140633590 S140630000_3_o2 — callback Havok/JobSystem
 85. L585 0x141b50730 S141b50000_0_o2 — registra callback de job (FUN_140d424d0)
 86. L585 0x140d424d0 S140d40000_2_o2 — callback de render targets
 87. L586 0x141b50690 S141b50000_0_o2 — JobSystem::Init (workers)
 88. L587 0x141ce6000 S141ce0000_6_o2 — init de subsistema de shader/BSGraphics
 89. L588 0x14289c2b0 S142890000_c_f4 — init de estado global/threads (TLS)
 90. L589 0x141ccda60 S141cc0000_d_o2 — init de subsistema interno
 91. L590 0x141cf6190 S141cf0000_6_o2 — BSProceduralLightningController::InitSDM
 92. L590 0x140d42580 S140d40000_2_o2 — callback de copia de render target
 93. L600 0x14012d650 S140120000_d_o2 — InitializeResourceHandle
 94. L606 0x141d0b390 S141d00000_b_o2 — init de ApplicationWindow/BSGraphics OS data
 95. L608 0x140d40840 S140d40000_0_o2 — ShaderTimer (timing de shader)
 96. L612 0x140d40910 S140d40000_0_o2 — init de dispatch/timing global
 97. L614 0x140d37db0 S140d30000_7_f4 — constroi scene graph (world root, sky, shadow)
 98. L615 0x140d3ce10 S140d30000_c_o2 — InitializeStaticServices
 99. L620 0x141b62e60 S141b60000_2_o2 — init de objeto/lock (DAT_145a6bda0)
100. L623 0x140cbc250 S140cb0000_c_f4 — init de job lists (mem context 0x56)
101. L624 0x14286e580 S142860000_e_f4 — init de memory manager/job pools (TLS)
102. L625 0x14286e550 S142860000_e_o2 — grava flag DAT_1467326da
103. L626 0x142860640 G142860640 — BSMTAManager::InitSDM (audio/MTA)
104. L627 0x142860570 S142860000_0_o2 — grava flag DAT_146723a40
105. L628 0x140d3c5a0 S140d30000_c_o2 — init de DebugOutput
106. L629 0x1400fb180 S1400f0000_b_o2 — TES::ShowLoadingMenu (Scaleform/UI)
107. L630 0x140b04c70 S140b00000_4_o2 — init de estado de menu/UI
108. L631 0x141d0b3b0 S141d00000_b_o2 — finaliza init de ApplicationWindow/BSGraphics
109. L635 0x140d1d310 S140d10000_d_f4 — BGSMoviePlayer::Create (Bink/video)
110. L637 0x140cec960 S140ce0000_c_f4 — BGSSaveLoadManager::Create (save/load)
111. L641 0x140d3eff0 S140d30000_e_o2 — Main_InitGameData (carrega ESM/BA2 de Data/)
112. L642 0x141ca3a10 S141ca0000_3_o2 — IOManager::LoadQueuedPriority
113. L648 0x140d3f5c0 S140d30000_f_o2_mnipoint3 — Main_InitStartCell (celula inicial)
114. L650 0x140d3f900 S140d30000_f_o2 — Main_InitPlayerStart (spawn jogador)
115. L655 0x142571ec0 S142570000_1_o2 — BSBethesdaPlatform::InitSDM (plataforma/Steam)
116. L657 0x141b670b0 S141b60000_7_o2 — WSAStartup(2.2) (Winsock/rede)
117. L660 0x141b09dd0 S141b00000_9_o2 — init de objeto de servico
118. L663 0x1409fd0c0 G1409fd0c0 — PipboyCompanionService::InitSDM
119. L669 0x14292d0e0 S142920000_d_o2 — getter Window_FUN (Setup/IsReady)
120. L673 0x140d53350 S140d50000_3_o2 — init/set de estado de render
121. L677 0x1412a1cb0 S1412a0000_1_o2 — inicia jogo apos window ready
122. L679 0x140bc5fb0 S140bc0000_5_o2 — fallback de inicio sem window
123. L681 0x1400fb360 S1400f0000_b_f4 — TES::HideLoadingMenu (UI)
124. L683 0x142485670 S142480000_5_o2 — WaitForSingleObject: sincroniza init de render
125. L684 0x140267d70 S140260000_7_f4 — NVFlex::Initialize (particulas/fisica GPU)
126. L686 0x14125b4a0 S141250000_b_f4_mbsscraparray-bstarrayheap-bstarray — Console::ExecuteCommand (comandos startup)
## 3. Primeiro D3D11/DXGI na cadeia
- `L545 0x140d42310 Main_InitRenderer` (`S140d40000_2_o2:302`) -> `BSGraphics::Renderer::Init` `0x141d09da0` (`G141d09da0`) -> `FUN_141d189b0` (`S141d10000_8_o2:459`) -> `BSGraphics::CreateD3DAndSwapChain` `0x141d17460` (`S141d10000_7_f2:242`).
- `CreateDXGIFactory` em `S141d10000_7_f2:244` (antes) e `D3D11CreateDeviceAndSwapChain` em `:312` (depois de `EnumAdapters`, `GetDisplayModeList`/`GetDeviceCaps`); únicos imports D3D11/DXGI do exe (`notes/16-pal-d3d11.md`).
- **Sem checagem de HRESULT**: ambos os retornos são ignorados; o init **não retorna false nem aborta** por falha D3D11/DXGI. PAL deve devolver COM fake não-nulo, pois `:246 pdxgifactory->EnumAdapters`, `:321 padapter->GetDesc` e `:333 DAT_146a8cb18->GetDevice` desreferenciam sem guarda.
- `GFSDK_SSAO_CreateContext_D3D11` em `:334` tem `status` checado (erro desliga SSAO via `FUN_141c91e10`); `NvAPI_Initialize` em `:326` desliga caminho NVIDIA se != 0.
## 4. Arrays de construtores estáticos do CRT (`units/016.json` + PE)
- `__xc_a` `DAT_142c18670` -> `__xc_z` `DAT_142c48850`: **24635 ponteiros** de código (24636 slots, índice 0 = 0x0); faixa `0x142936f90..0x142b51570`; ~16351 `?FUN_*`, 6473 `??__E` (atexit), 920 `?Init*`, 287 `?Register*`, 131 `RegisterINISetting`, 110 `InitGameSetting`, 81 `RegisterExitDestructor`, 59 `RegisterSPropModName`, Havok `hkClassInit*`, 873 UTs.
- `__xi_a` `DAT_142c48858` -> `__xi_z` `DAT_142c48880`: **4 ponteiros** (5 slots, último = 0x0): 0x142936ec0 (`FUN_142936ec0`, `pre_c_init`: `__set_app_type`/`check_managed_app`), 0x142936acc (`__atonexitinit`: `_calloc_crt` + `EncodePointer`), 0x14293792c (`__isa_available_init`), 0x142937c58 (`FUN_142937c58`, `_setargv`).
- Todos os ponteiros estão em `f4_decomp/build/units/*.json` (24635/24635 e 4/4 resolvidos); `_initterm_e` roda xi antes de xc, e falha em xi != 0 faz `FUN_142937014` retornar 255 antes de WinMain.
## 5. Marcos M0..M6 de boot headless e PAL mínimo
- **M0** entrada do NRO (antes do CRT): `f4_boot_log("M0 entry")` em `sdmc:/switch/f4data/boot.log`. PAL: `fsdevMountSdmc`, log com `fopen`/`fwrite` (hook fraco `f4_boot_log`).
- **M1** CRT: logar em `_initterm_e`/`_initterm` (shim nosso) `xi=4`, `xc=24635`, início/fim; PAL: imagem de dados + relocações do PE em `0x140000000`, TLS (`DAT_146a8c9c0`), heap/CRT (`_calloc_crt`, `EncodePointer`, `_ismbblead`), `_initterm*` e Win32 de construtores; sem isso os 24635 inicializadores (INI/settings/atexit) não rodam.
- **M2** WinMain `0x140d35930` (hInstance=`&__ImageBase`, cmdline, showCmd) e **M4** retorno `true` de `FUN_140d360a0` (logar no wrapper do entrypoint em torno da chamada a WinMain).
- **M3** sub-etapas de `FUN_140d360a0`, por linha: `M3a` L379-391 COM+path+FindWindowA (PAL `CoInitialize` no-op, `FindWindowA`=NULL); `M3b` L392-427 SDM/heap/RNG/Havok/INI (PAL kernel32+advapi registry+file); `M3c` L428-542 managers/FileFinder/"DATA" (PAL file I/O → `sdmc:/switch/f4data/Data`); `M3d` L545 `Main_InitRenderer` (PAL `pal_d3d11.o` + user32/gdi32 janela/GetDC/GetDeviceCaps); `M3e` L546-666 ESM/BA2/Input/JobSystem/scene graph/save/Bink/WSAStartup (PAL threads/CS/TLS/ws2_32 stub); `M3f` L667-687 window Setup/IsReady/Console (PAL user32 mensagens + WaitForSingleObject).
- **M5** `FUN_140d36d50`: logar a cada N=100 iterações (BSSystemMonitor, Run_WindowsMessageLoop, GetActiveWindow, Sleep, OnIdle, bQuit); PAL `Sleep`/`GetActiveWindow`/`PeekMessage`/`DispatchMessage` + TESAudio/Scaleform stubs. **M6** `FUN_140d36e50` (`Main::Shutdown`) ao sair do loop.
- Ordem de habilitação recomendada: M0 -> M1 -> M2 -> M3a/M3b -> M3c -> M3d (D3D11 fake) -> M3e/M3f -> M4 -> M5 -> M6; cada marco com `fflush` no boot.log para localizar a primeira falha sem Vulkan.
