# Ollama on Railway

Run [Ollama](https://github.com/ollama/ollama), the self-hosted LLM server, on Railway. Your own private LLM API instead of the OpenAI API: run open models such as Qwen, Gemma, Llama and DeepSeek on CPU, for chat, embeddings and the OpenAI-compatible `/v1` API, behind an API key.

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/ollama-or-self-hosted-llm-api-openai-api?utm_medium=integration&utm_source=template&utm_campaign=ollama)

## What you get

- The official Ollama build, pinned to a tested stable release, with only the CPU parts kept. Railway has no GPUs, and the GPU libraries are most of the upstream image's 3.4 GB.
- The API behind a key from the first boot. Ollama has no login of its own, so the template runs it on localhost and puts [Caddy](https://caddyserver.com) in front: every request must send `Authorization: Bearer <API_KEY>`. The key is generated for you.
- A starting model, `qwen3:1.7b`, pulled on the first boot. Change `MODELS` to pull others.
- Models on a volume, so redeploys don't download them again.
- Daily checks for new Ollama and Caddy releases. Each one is smoke-tested before it reaches you.

## After deploying

1. Wait for the first model to download. The deploy logs say `Pulled model qwen3:1.7b` when it is ready, usually within a few minutes.
2. Copy `API_KEY` from the service's **Variables** tab.
3. Call the API on the service's public URL:

   ```bash
   curl https://<your-domain>/api/chat \
     -H "Authorization: Bearer $API_KEY" \
     -d '{"model": "qwen3:1.7b", "messages": [{"role": "user", "content": "Hello"}]}'
   ```

   Or point any OpenAI client at `https://<your-domain>/v1` with `API_KEY` as its API key.

From another service in the same Railway project, use the private network and skip the public internet: `http://${{Ollama.RAILWAY_PRIVATE_DOMAIN}}:8080`, with the same key. To chat in a browser, deploy [Open WebUI](https://github.com/railhost/open-webui-railway) next to it and add this URL and key under **Admin Panel → Settings → Connections**, as an OpenAI connection (`.../v1`) or an Ollama connection.

## Variables

| Variable | Default | Purpose |
|---|---|---|
| `API_KEY` | generated | Every request must send `Authorization: Bearer <API_KEY>`. The server refuses to start without one |
| `MODELS` | `qwen3:1.7b` | Models to pull on boot, separated by commas, such as `qwen3:1.7b,nomic-embed-text`. Names come from [ollama.com/library](https://ollama.com/library). Models already on the volume are skipped |

You can also pull and delete models through the API (`/api/pull`, `/api/delete`) with the key. Removing a name from `MODELS` does not delete the model.

Ollama's own settings work as variables too, for example `OLLAMA_KEEP_ALIVE` (how long a model stays in memory after a request, default `5m`), `OLLAMA_CONTEXT_LENGTH` and `OLLAMA_NUM_PARALLEL`. See `ollama serve --help`. Don't change `OLLAMA_HOST`: Ollama must stay on localhost behind the key. Public networking should point at port `8080`.

`/health` answers without the key, for Railway's healthcheck. It tells only whether Ollama is running.

## Storage

The volume is mounted at `/data`; models live in `/data/models`. Size it for the models you pull: `qwen3:1.7b` takes 1.4 GB, 7B to 8B models about 5 GB.

## Memory and speed

This template runs models on CPU. A model needs roughly its download size in memory while loaded, plus some for the context. Small models (under 4B) answer at a usable speed; 7B to 8B models work but are slow, and larger ones need a GPU. Ollama unloads a model five minutes after the last request, so memory use drops when the API is idle.

## Updates

A GitHub Action checks Ollama's and Caddy's releases once a day. When there is a new one, it builds the template on it and runs the smoke test (`scripts/smoke-test.sh`). Only releases that pass are merged. Failures open an issue instead.

When a bump lands, Railway shows an **update available** notice in your project. Updates are opt-in: apply them when it suits you. Your volume and models are kept.

## Local testing

`scripts/smoke-test.sh` builds the image and starts it from `docker-compose.yml` with a tiny model (`smollm2:135m`). It checks that the server runs as an unprivileged user, that the API refuses requests without the right key, that the key works, that the model from `MODELS` is pulled, that chat works over the Ollama and the OpenAI-style API and streams, that models survive a restart, and that the server refuses to start without a key.

## License

The files in this repository are MIT licensed. Ollama is released under the [MIT license](https://github.com/ollama/ollama/blob/main/LICENSE) and Caddy under the [Apache 2.0 license](https://github.com/caddyserver/caddy/blob/master/LICENSE). Each model has its own license; check it on [ollama.com/library](https://ollama.com/library) before you use it.
