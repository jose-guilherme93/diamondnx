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
