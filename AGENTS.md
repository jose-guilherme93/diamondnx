# AGENTS.md — regras de trabalho neste repo (DiamondNX)

Vale para todo agente (humano ou IA) que escrever código neste projeto,
**sem exceção e para todo lote de código gerado** — bridges, guards,
wrappers, portes de funções, patches e integrações.

## Processo de desenvolvimento (ordem do mantenedor)

1. **Portar primeiro, testar no fim.** Não usar Eden nem Switch como gate
   durante o desenvolvimento. O hardware é o juiz final, depois que o port
   estiver estaticamente completo. Validação durante o desenvolvimento =
   compilação cross (devkitA64, flags do `build-local/boot/link/build.sh`) + `nm`.
2. **Escrever muito código, em paralelo.** Dividir o trabalho em frentes por
   subsistema; cada frente traduz função por função a partir do fonte
   descompilado (NUNCA editar `f4_decomp/` nem `megaton/` — somente leitura).
3. **Subagentes de desenvolvimento: somente `opencode-go/iceman-contributor-free`**
   (o iceman gratuito), salvo ordem expressa em contrário do mantenedor.
4. **O CRÍTICO é sempre o DeepSeek Flash** — `opencode-go/deepseek-v4.1-flash` —
   em todas as etapas (1, 2 e 3) e para todo lote de código, sem exceção.
   As sessões dos críticos A e B são reutilizadas entre lotes (follow-up na
   mesma sessão) para manter a memória das auditorias anteriores.

## Cadeia obrigatória de críticos (para TUDO que for gerado)

Nenhum lote de código é considerado pronto sem passar pelas três etapas,
nesta ordem:

### Etapa 1 — Crítico 1
Um subagent revisor lê integralmente cada arquivo novo/alterado e responde,
por arquivo, se:
- há deref de ponteiro sem validação em todos os níveis da cadeia
  (null + range via `svcQueryMemory`, estilo `svcQueryMemory`/RW-range do projeto);
- o valor retornado no caminho de guarda é compatível com o que os callers
  esperam (conferido contra o corpo real no decomp);
- há vazamento de memória/recursos nos caminhos novos (early-return que pula
  cleanup, alocação sem free correspondente);
- há UB/lint: strict-aliasing, alinhamento, signed/unsigned, não-inicializado,
  casts inseguros, asm labels/manglings errados, o que `-fpermissive`/`-w`
  esconde (compilar sem `-fpermissive` como diagnóstico);
- offsets/sizes/estruturas têm fonte citada (decomp/disasm), não foram chutados;
- há risco de concorrência/estado global entre threads.
O Crítico 1 **corrige no lugar** tudo que for defeito claro (recompilando cada
TU alterado) e escreve relatório com severidades.

### Etapa 2 — Crítico 2
Um SEGUNDO subagent revisor, independente, audita o código **depois** das
correções do Crítico 1 — incluindo re-verificar se cada correção do Crítico 1
está realmente certa (não só aplicada) — com o mesmo checklist, mais:
- regressões introduzidas pelas correções;
- consistência entre arquivos (headers compartilhados, protocolos de pacotes,
  layouts replicados em mais de um TU);
- o mesmo símbolo definido em dois lugares / alias para o alvo errado.
Também corrige no lugar o que for defeito claro e escreve relatório.

### Etapa 3 — Revisão conjunta final (os dois críticos)
Os dois críticos revisam **o código inteiro mais uma vez**, já com as
correções um do outro aplicadas: cada um reaudita tudo (incluindo os trechos
que ele próprio corrigiu e os do outro), corrige o que restar e os dois
entregam, ao final, o código verificado em profundidade + relatório final
consolidado (achados por arquivo/severidade, o que foi corrigido por quem,
e bloqueadores que exigem decisão — nunca inventar dado sem fonte).

Só depois da Etapa 3 o lote é integrado/linkado como pronto. Se uma etapa
encontrar defeito novo, volta-se ao checklist dela antes de avançar.

## Convenções rápidas

- Não editar `f4_decomp/` nem `megaton/` (somente leitura).
- Frentes de tradução trabalham em workdirs próprios
  (`build-local/work*/`) e entregam linhas exatas de integração para
  `build-local/boot/link/build.sh`; quem integra é o coordenador.
- Correções de crash no padrão do projeto: guardas estreitas em bridges sob
  `build-local/boot/link/`, validadas contra o corpo real, com a condição e
  o retorno seguro documentados no comentário do código.
- Registrar cada integração na nota técnica vigente em `notes/` e commitar.
