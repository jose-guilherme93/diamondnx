# 09 — Varredura dos modelos gratuitos (OpenCode Go ativo)

Data: 2026-12-23
Método: um probe por modelo (subagente isolado, sem ferramentas), pedindo
(1) identificar-se, (2) diferença entre `std::atomic` e `std::mutex` em C++17 e
(3) uma função FNV-1a 64 bits sobre `std::string_view`. Probes repetidos uma vez
em caso de timeout. Custo: US$ 0 (modelos grátis). Não é benchmark de
profundidade — é teste de disponibilidade e correção básica.

Contexto: a conta está com **OpenCode Go ativo**; o provedor recusa alguns
modelos free do OpenCode API com `OpenCode Go is active. Switch to an OpenCode
Go model to keep going.` (os mesmos que funcionavam antes). A varredura achou
27 modelos com custo zero no catálogo.

## Resultado (27 modelos)

### Funcionaram e responderam corretamente (11)

| Modelo | Observação |
|---|---|
| `opencode/flint-v1.1-free` | Probe correto; em uso pelo squad (`execute` e afins). |
| `opencode/iceman-free` | Probe correto. |
| `opencode/nemotron-3.5-lightning-free` | Probe correto. |
| `nvidia/qwen/qwen4-35b-a3b` | Probe correto. |
| `nvidia/thinkingmachines/inkling-2-mini` | Probe correto. |
| `nvidia/thinkingmachines/inkling-2-small` | Probe correto. |
| `nvidia/z-ai/glm-5.3-flash` | Probe correto (código C++ mais completo). |
| `nvidia/nvidia/nemotron-3.5-lightning-30b-a3b` | Resposta correta em texto; no código usa `static_cast<uint64_t>(char)` — bug de extensão de sinal se byte ≥ 0x80. |
| `nvidia/nvidia/nemotron-3.5-super-vl-120b-a12b` | Probe correto (modelo VL). |
| `nvidia/nvidia/nemotron-3-nano-omni-30b-a3b-reasoning` | Probe correto. |
| `nvidia/poolside/laguna-xs-2.1` | Probe correto. |

### Bloqueados pela política "OpenCode Go ativo" (6)

`opencode/deepseek-v4.1-flash-free`, `opencode/big-pickle`,
`opencode/muse-ember-1.1-free`, `opencode/hy4-flash-free`,
`opencode/mimo-v2.6-flash-free`, `opencode/nemotron-3.5-super-vl-free`.

### Exigem ajuste de privacidade na conta (2)

`opencode-go/iceman-contributor-free` e `opencode-go/beam-contributor`:
"Every provider serving this model trains on request data. Turn on 'Allow paid
endpoints that train on request data'…". Decisão do dono da conta.

### Erro de função/ponta na NVIDIA (3)

`nvidia/nvidia/nemotron-3-ultra-550b-a55b` (function not found),
`nvidia/nvidia/ising-calibration-1.5-31b` (DEGRADED function),
`nvidia/nvidia/llama-3.1-nemotron-safety-guard-8b-v3` (function not found).

### Timeout nas duas tentativas (5)

`nvidia/moonshotai/kimi-k3.1-pro`, `nvidia/stepfun-ai/step-5-preview`,
`nvidia/nvidia/nemotron-3.5-bolt-e4b`, `nvidia/minimaxai/minimax-m3.1-flash`,
`nvidia/nvidia/riva-translate-4b-instruct-v2` (este é de tradução, não de
código).

## Uso no squad

Modelos aprovados no squad: todos os 27 grátis. As funções usam os que
funcionaram; o `execute`/`executor` rodam no `opencode/flint-v1.1-free`.
