# 28 — mudança de processo (30/12): Eden fora do caminho crítico

## Decisão do usuário
Eden usado como gate bloqueante em toda integração **atrasou** o port:
cada rodada Eden custa ~90s+ (mais logs de GB no tmpfs) e, pior, **PASS no
Eden não prediz HW** — o Eden tolera página-zero/endereços baixos e tem
allocator/heap diferentes. As integrações 63–76 provaram: cada crash HW é
uma classe que o Eden não reproduz. O juiz sempre foi o hardware.

## Novo fluxo (a partir daqui)
1. **Tradução estática em massa**: ler o fonte descompilado (`f4_decomp/`,
   somente leitura) + sketches das auditorias `build-local/static-*/REPORT.md`
   e escrever bridges/guards/reimplementações em paralelo (várias frentes).
2. **Validação só por compilação** (cross g++ devkitPro, flags do `build.sh`):
   syntax/símbolos. Sem Eden.
3. **Um link só** da live (`build-local/boot/link/build.sh`) com todos os
   bridges da rodada → ELF/NRO/NSP.
4. **Hardware decide**: instala no Switch, lê `/switch/f4data/boot.log` +
   crash_reports, próximo lote de guardas a partir do PC/LR real.

Eden fica opcional/diagnóstico — nunca mais gate obrigatório por integração.

## Estado herdado (descoberto nesta sessão)
A live já está na **integ78** (além do documentado na nota 27, que parou na
integ76): P2/P4/P4b/P5/P6/P7/P8/P9a/P10/P11/P12 (compilefiles), ScatterTable
R3 + sphere R4 + FUN_1401204b0 R5 + SetEncounterZone R7 + SettingUpdated R8
(pctor), sendui G5, tesfilechecked/tesqueststartup/loadcellguards/
prerenderguard (cell), havok R1/R2/R3/R6/R8, StartNewGame R6b. Sempre
confirmar via grep no `build.sh` antes de implementar um item "pendente".

## Rodada atual (integ79, sem Eden)
4 frentes em paralelo escrevendo código em workdirs isolados
(`build-local/work77-{pctor,compilefiles,menuhal,cell}/`):
- pctor: ranks além do R8 na cadeia TESForm C2 -> PlayerCharacter C2
- compilefiles: itens P13+/R9/R11/R13+ ainda não integrados
- menuhal: G2 PM-gate (se ausente) + pixels HAL BeginFrame/DisplayMovie +
  FUN_1421aba80 heap-null
- cell: DoBeforeNewOrLoad real + sites pós-LoadCell-entry até o 1º frame

Integração: colar os .cpp na live, registrar objcopy/LINK_OBJS no build.sh
na ordem indicada em cada README de frente, linkar 1x, empacotar NSP e
testar no HW. Registrar o resultado aqui (integ79).

## Resultado integ79 (30/12 noite, sem Eden)
4 frentes entregaram código (work dirs `work77-{pctor,compilefiles,menuhal,cell}/`),
tudo integrado na live e **link OK de primeira rodada completa** (rc=0):
- menuhal77: wrappers BeginScene/EndScene/DisplayMovie com gate svcQuery
  (reais Begin/End = stubs renomeados — corpo real não está linkado) +
  FUN_1421aba80 svcQuery substituindo o heapguard antigo (definição de
  `g_as3real_heapcomp` movida p/ menuhal77.cpp). Flag SD nova `f4boot_menuhal77`.
- cf77_guards: P13 Object::FUN_1400fde70, P14 Data_1405e07d0, P15 MakeDefault
  chain, P16 SetModel (latente).
- cell77: C1 RemoveTempEffectsForCell (alias TES*), C2 ReleaseCell null-mgr.
- pctor_guards77: W77-1 TeleportPath C1/C2, W77-2 AIProcess C1, W77-3 FUN_14124d2f0.
NSP: `diamondnx-storage/nsp/fo4_integ79.nsp` (59MB, sha256 fb2768c3…).
**HW pendente: Switch em sleep profundo (EHOSTUNREACH 192.168.100.55)** —
acordar com Power físico, instalar via DBI MTP storage5, ler boot.log.
Correções de infra no caminho: symlinks p/ datablob.bin e switch_f4.ld em
~/Projects/diamondnx (farm antigo com paths absolutos).

## integ80 (rodada "port completo primeiro", 8 frentes, sem Eden/Switch)
Integrado e link OK (rc=0) até aqui:
- sys: bhkTaskSchedule real + executor inline Havok (flag f4boot_havok_no_inline),
  LoadHavokData wrapper, ReleaseSourceVoice, input queue producer.
- scaleform78: Loader::CreateMovie x2, Movie::Advance, StateBag impls reais.
  MapFont real NÃO linkado (objeto inteiro traz ~30 undefs TU-namespaced;
  wrapper retorna false/fallback) — revisitar com extração por função.
- gameflow: vcall off-by-one A1/A2 (patch), R8 primário do Swap (rename-wrapper),
  PromoteLargeRefs, doblasync alias TES*, LoadCell tail T1/T2.
- halvks: BeginScene real via delegate no halv78.o (rename de TU quebrou
  callers da mangling original — revertido), EndScene dispatch real,
  renderer P-F (stride snapshot/hash/rejects/binds16/vb_start) + P-H spinlock.
- pal: SRWLock/CondVar/WFMO/affinity reais (pal_core enfraquecido via objcopy),
  jobs wait real por handle substituindo coop stubs.
- census: 111.349 stubs weak restantes no ELF (UI 9.5k, TES 16.9k, Actor 4.8k,
  Havok 7.6k, Renderer 1.9k, Dados 17k, Misc 53k). 10 vtables reais linkadas
  (low-subvt: TESWorldSpace, HUD/Pause/Console/Cursor/MessageBox/Container/
  SleepWait/Barter menus, TESObjectSTAT); PC/ARMO/LIGH/AlchemyItem (12-24
  subvts) deferidas aguardando ctor patches (padrão patch_*_ctor.py).
Pendentes: frentes renderer-closure e data-path (iceman) + subagent crítico
(work79-critic) auditando todo TU gerado (nulls/leaks/lint/retornos).

## integ80 (continuação, ainda sem Eden/Switch)
- renderer-closure: link conservador com **0 indefinidos** (provado). Restam
  shims InitWindows (real existe, precisa PAL de janela), InitD3D (PAL ok),
  InitOcclusion/EventQueries + InitImagespaceLUT (no-op) → frente
  work78-palquery implementando ops PAL CreateQuery/CreateTexture3D + corpos.
- data-path: BSFile/Archive2/SDirectory2/FileFinder já reais; 6.408 W são
  majoritariamente cópias sob outro namespace de TU → frente work78-dataalias
  gerando defsyms 1:1 verificados.
- **Etapa 3 concluída (dois críticos DeepSeek Flash, relatórios
  work79-final-ca/ e work79-final-cb/)**: BUILD OK rc=0, link final limpo.
  Achados graves corrigidos só nesta etapa: overflow u32 do pal_ring_begin,
  parser do ring com offsets errados (uploads nunca copiavam payload),
  pools PAL com vptr nula (boot pula .init_array), SleepConditionVariableSRW
  invertido, layout do Havok MTS fabricado errado (fechado via disasm),
  worker Havok real com mismatch LP64/deadlock -> runner sequencial inline,
  ranges de guards subdimensionados (cell77/loadcell_tail/promote/swap/
  doblasync), Sleep(0) nos spins do bridge, cap real >64MiB no Texture3D.
  dataalias: 66/66 aliases conferidos no ELF final. Regras de compilação
  adicionadas ao build.sh p/ renderer_init_bridge/d3d11_ring/shader_dxbc
  (antes .o pré-buildados). NSP integ80: diamondnx-storage/nsp/fo4_integ80.nsp
  (59MB, sha256 0d1836c9…). Bloqueadores nomeados p/ próximas camadas:
  worker Havok real multithread, MapFont fallback, wrapper NiBinaryStream::Read
  sem guarda, lacunas PAL (GetDesc/query GPU readback), ctor patches das
  vtables grandes (PC/ARMO/LIGH/Alchemy), InitWindows real (PAL de janela).
  TODO o código segue a cadeia AGENTS.md: crítico = sempre DeepSeek Flash.
## integ81 FECHADA (31/12) — cadeia de críticos completa nos dois sentidos
Lote: worker Havok real cooperativo (LP64 por disasm + prova de deadlock do
bloqueante), InitWindows real + PAL de janela Win32 real (pump HID->mensagens),
PAL2 (GetDesc 3D/SRV/Sampler/Buffer, VkQueryPool begin/end), 7 vtables grandes
com ctor patches compostos sobre guards existentes (PC 24 subvts incluído),
MapFont REAL completo (extração recursiva COMDAT + 2 templates portadas +
defsyms verificados), fence/query robustness (reset pré-submit, recovery com
barrier PRESENT_SRC, pool 2048 + fakes tipados, logs rate-limited).
Críticos DeepSeek A/B (Etapas 1-3 + re-verificações, SEMPRE só relatando —
ver correção abaixo): todos os itens corrigidos pelo iceman e re-verificados.
NSP: diamondnx-storage/nsp/fo4_integ81.nsp (59MB, sha256 10874b87…), BUILD OK.
Residuais nomeados aceitos: readback de query (canal renderer->PAL inexistente),
AlchemyItem dtor + slots Fader/PipBoy ret_zero, StartMenuBase/MISC vtables stub,
worker Havok multithread real, present-fail pós-submit, thrash do dedup ring
de draw-skip com >32 chaves, type==0x04 bypass (padrão do projeto).

## integ82 fechada p/ teste HW (31/12)
NSP fo4_integ82.nsp sha256 7200b0da… (BUILD OK). Conteúdo: query readback real
(slots+generação+recycle, cap 2048 unificado), save completo (SaveGame+Open+
GenerateSaveFileName, DeleteFileA incondicional em write, alias do stub interno),
input G1/G2/G3 (dispatch MenuControls direto, edges acumuladas, WM_* sintetizadas),
Menu2 (ctor MainMenu headless-safe por patch de branch), census2 (74 aliases,
3 alvos locais globalizados), vtables Alchemy/Fader/PipBoy/MISC com slots reais
(+fechamento recursivo vtslots2/3/4/5: extrações gc + 350+ defsyms; 4 bloqueados
fechados por reconstrução documentada — Set/StartExamineMode — stub seguro
EnableOtherEvent e padrão Q* do QZoomOut), SDirectory2 reparada de verdade
(offset 0x1C40, svcQuery, wiring compilado no M3a; fallback folha vazia válida),
StringManager normalizado (produtor compacto + ResolveLowercase autocontido;
crítico A APROVOU os 4 itens). Crítico B aprovou query/save/menu/input com
residuais nomeados (readback latência 1 frame, thrash dedup >32 chaves).
NÃO integrado: forcing do heap Scaleform (work83-sfheap2 rebase pronto e
linkado em variante; aguarda críticos + promoção gated — hang pré-existente
no PC factory a revalidar em runtime).
HW integ81 (31/12): crash TexDB (root null) — corrigido por sdtree+guard;
crash StringManager (ABI hidden-ret) — corrigido por stringfix.

## Correção de papéis (31/12, ordem do mantenedor)
Crítico DeepSeek Flash SÓ critica/relata — NUNCA escreve código (AGENTS.md
regra 5). Quem escreve todo o código, inclusive aplicar correções dos
relatórios, é o iceman. As rodadas integ79/80/81-inicial tiveram críticos
editando in-place (histórico); daqui em diante: DeepSeek relata → iceman
corrige → DeepSeek re-verifica.
- **Subagent crítico (work79-critic/RELATORIO.md)**: auditou os 15 TUs gerados,
  corrigiu in-place (relink rc=0): UB va_list em cell77/promote/loadcell_tail78,
  range-check de pc no pctor W77-3, null/caps/overflow de usLink no scheduler
  Havok, derefs sem range em audio-release/input-producer/menu_poll/doblasync,
  strict-aliasing->memcpy no cf77, owner writable no menuhal77. Todos os TUs
  compilam também SEM -fpermissive/-w (exit 0). Limpo: loadhavok_guard.
