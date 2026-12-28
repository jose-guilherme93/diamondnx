# Continuação — estado em 28/12/2026 ~01:35 (para retomar em nova sessão)

Este arquivo é o ponto de partida. Leia junto: `notes/25-continuacao-20261227.md` (histórico),
`notes/24-switch-testing.md` (procedimento Switch/DBI), `CONTRIBUTING.md` (build/Eden),
e os reports em `notes/subagent-reports-20261228/`.

## Onde paramos (build live atual = integ30, NÃO testada completa no HW)

Última NSP instalada/testada no Switch: **integ30** (`/tmp/opencode/fo4_integ30.nsp`,
sha256 `194e862a0c5344629ecee69964f274f2523d1793f3caab3659f04cd2b933e03e` — artefato em
/tmp, reconstruir com os comandos abaixo). O teste HW da integ30 foi interrompido
(screenshot timeout durante IGDT; resultado desconhecido — **primeiro passo amanhã:
ler `/switch/f4data/boot.log` via FTP/DBI e ver se bootou limpo, crashou ou travou**).

### Composição da live (build-local/boot/link/build.sh, tudo Eden PASS 13/13)

- Eager Vulkan atrás da flag `vk_init_eager` (consoleExit cedo + f4vk_init no PAL) — **essencial no HW**
- jobthr guard (CreateThread cap; flag `job_threads_coop` = 0 threads reais — **essencial no HW**)
- sdir2 (InitSDM real quando singleton NULL) + bfdec_guard (FUN_141b10bf0) + guards ScatterTable10200/Find + RefPtr FUN_141b41d70 (svcQueryMemory) + RefNode FUN_141b41ed0
- RenderFunc guard + AdvanceMenus real com mirror (advbody: snapshot/restore + scrap copy-ctor dst+24)
- Dispatch: RegisterMenu real delegate DESLIGADO (crash kernel SetAt HW), dispatcher canonical loop real, PM com cap-check, AddMessage real só com queue header são
- Layout unificado (10 units recompiladas `.layout.o`): queue size=1, PMprobe FOUND MainMenu, factory chamada — **mas integração causou 3 crashes HW em sequência** (ScatterTable10200 Find, RefPtr assign, BSTArray Find), todos guardados; integ30 é a primeira com os 3 guards
- sfrend: tail FUN_142043af0 REAL religado (SFRTAIL_ENABLE=1), chain ScaleformRenderer montada
- formload staged BRIDGE-ONLY (sem recompilar _6/_7): intercepta FUN_140130e60 via objcopy em bsfile_tes.o, registra .esms, parse deferido após frame 1 via hook no renderer. Toggle rollback: flag `f4formload_defer_all`
- sfheap ABI (FUN_142112ef0/f00 forward x1) integrado; heap real NÃO (fake heap mantido)

### Estado HW verificado (último limpo = integ22/integ21b)

Boot completo M0–M6 limpo, frame 1 apresentado, formload base parseado
(recordCount=1741622), AdvanceMenus retornando, saída limpa pra HOME.
Integ23+ (layout) crashou 3x em pontos sucessivos já guardados; resto pendente de teste.

## FLAGS no SD do Switch (sdmc:/switch/f4data/)

- `vk_init_eager` ✅ MANTER (sem ela o Vulkan trava pós-TES)
- `job_threads_coop` ✅ MANTER (threads reais travam o frame 1 no HW)
- `f4formload_defer_all` — deletado por último (staged ON é o default)
- `f4boot_loop_n` — **NÃO recriar com valor alto** (100k travou o Switch, usuário precisou reiniciar). Arquivos `.disabled/.disabled2` podem existir; inofensivos.
- Loop default = 100 (sai limpo pra HOME em ~20s)

## ⚠️ PERIGOS / LIÇÕES (ler antes de mexer)

1. **NUNCA recompilar `_6_o2/_7_o2` (data_work9) das sources de `boot/link/data_work9/src/`** — quebra o HW (crash em SortAndLoadPlugins/TES ctor) mesmo com Eden PASS e flags idênticas. As sources que geraram os objetos pré-compilados viviam em `/tmp/opencode/data_work9/src_*` (perdidas). Objetos atuais = backups em `/tmp/opencode/bak_preformload/` (se /tmp sobreviver) — senão, NÃO recompilar esses dois units de jeito nenhum; usar só objcopy-rename/bridge.
2. Eden tolera endereços baixos/garbage; HW não. Todo guard novo valida com `svcQueryMemory` (ver `f4_ptr_mapped_rw` em bfdec_guard.cpp), não só range.
3. `/tmp` é tmpfs (RAM) — reports importantes foram copiados para `notes/subagent-reports-20261228/`. NSPs em /tmp somem no desligamento: reconstruir (abaixo).
4. Comandos pesados sempre: `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<único> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- ...`
5. Switch: IP 192.168.100.55 (Wi-Fi instável, ping com jitter alto; sys-botbase cai durante IGDT pesado). Ordem dos tiles muda por último jogado — SEMPRE screenshot antes de A; Fallout 4 = Vault Boy (NÃO confundir com Fallout 3 = máscara de gás). DBI abre com DOWN×5+A para modo MTP; NSP vai para storage5 `/0100000000ff4000.nsp`; boot.log/crashes em storage0.

## PENDÊNCIAS (ordem de prioridade)

1. **Testar integ30 no HW** (ler boot.log atual primeiro; se crashou, próximo guard).
2. **menu_swf3 INTEGRADO? NÃO** — variante em `build-local/menu_swf3_work/` obteve
   **CreateMovie retornando MovieDef não-null no Eden** (run menu_swf3_by, ver
   `notes/subagent-reports-20261228/menu_swf3_report.md` continuação). Falta:
   integrar as mudanças (muitos fixes: placement-new global dos MemoryHeaps,
   trampolines HashSet, TextFieldDef TU real, ConstShapeNoStyles vtable,
   BeginSWFLoading bypass com self-inflate CWS→FWS, Execute bypass) na live,
   passo a passo com Eden PASS + HW a cada lote. Resta no jogo: Execute real
   (slot2 mis-mapped) + layout LoadProcess.
3. **inittes_work**: Furniture/RegisterDatabase/FUN_1401ef280-split provados no Eden,
   mas a integração recompila `_7_o2` — **bloqueado pelo perigo nº1**. Integrar só
   quando as sources exatas do _7 forem recuperadas ou via objcopy-rename das
   funções individuais sem recompilar o objeto inteiro.
4. **sfheap2 rh0**: integração adiada (10 recompiles + defsym) — sem o forcing de
   InitializeStaticServices o vf1 não roda na live. rh1 (root heap real) trava no mapper; não usar.
5. Layout residuals: OpenClose Notify skip (slot1 MSVC dispatch), intro-video/ViewSwitcher
   skips no MainMenu C1, enum UI_MESSAGE_FORCE_HIDE (10 vs 4).
6. HW: fotografar frame apresentado (janela ~13–20s; screenshot durante IGDT falha por timeout do sys-botbase).

## Comandos rápidos

```bash
source notes/env.sh
# build live (recompila guards/renderer/boot_entry + linka; NÃO recompila data_work9 _6/_7)
flock -w 600 /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=build-$(date +%s) \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash build-local/boot/link/build.sh --link-only
# Eden gate (obrigatório antes de NSP)
flock -w 600 /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=pf-$(date +%s) \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash tools-local/eden_preflight.sh \
  --name check --secs 90 --full-init 1 --all-ctors 1 --profile baseline build-local/boot/f4boot.nro
# NSP limpa (exefs SÓ main+main.npdm — remover main.nro do stage!)
rm -f /tmp/opencode/f4nsp_stage/exefs/main.nro
tools-local/devkitpro/tools/bin/elf2nso build-local/boot/f4boot.elf /tmp/opencode/f4nsp_stage/exefs/main
hacbrewpack -k local/prod_sanitized.keys --titleid 0x0100000000ff4000 --keygeneration 1 --nologo --noromfs \
  --exefsdir /tmp/opencode/f4nsp_stage/exefs --controldir /tmp/opencode/f4nsp_stage/control \
  --nspdir /tmp/opencode/f4nsp_out --tempdir /tmp/opencode/f4nsp_temp --ncadir /tmp/opencode/f4nsp_nca
```

Modelo de subagentes: `opencode-go/muse-ember-1.1` (barato, preferência do usuário).
