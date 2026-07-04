# ai_services

Microsservico local usado pelo editor Mugetsu para gerar icones de spell com a API da OpenAI.

## Uso

```bash
cd ai_services
npm install
cp .env.example .env
# edite .env e preencha OPENAI_API_KEY
npm start
```

O cliente Mugetsu usa `http://127.0.0.1:8787` por padrao na tela `INSERT -> AI Help`.

`OPENAI_IMAGE_BACKGROUND=transparent` e o padrao do servico para PNGs virem com
alpha real. Se algum modelo recusar esse parametro, o servico tenta novamente sem
ele. Use `OPENAI_IMAGE_BACKGROUND=none` se quiser desativar explicitamente.

## Endpoints

- `GET /health`: status simples do servico.
- `POST /icons/generate`: gera um PNG em base64.
- `POST /icons/generate-batch`: gera varios PNGs em base64, um prompt por icone.
- `POST /animations/generate`: gera uma spritesheet PNG em base64.
- `POST /animations/generate-batch`: gera varias spritesheets PNG em base64.
- `POST /sprites/generate`: gera uma spritesheet de personagem/parte em base64.
- `POST /sprites/generate-batch`: gera varias spritesheets de personagem/partes.
- `POST /tilesets/generate`: gera um tileset PNG em base64 para `assets/tilesets`.
- `POST /tilesets/generate-batch`: gera varios tilesets PNG em base64.

Payload:

```json
{
  "prompt": "icone de tecnica azul, energia concentrada",
  "size": "1024x1024",
  "outputFormat": "png"
}
```

Payload batch:

```json
{
  "size": "1024x1024",
  "outputFormat": "png",
  "icons": [
    { "prompt": "icone de tecnica azul, energia concentrada" },
    { "prompt": "icone de tecnica de fogo, chama circular" }
  ]
}
```

Payload de animacao:

```json
{
  "prompt": "explosao de chakra azul em 6 frames",
  "frames": 6,
  "size": "1536x1024",
  "outputFormat": "png"
}
```

Payload batch de animacao:

```json
{
  "size": "1536x1024",
  "outputFormat": "png",
  "animations": [
    { "prompt": "explosao de chakra azul", "frames": 6 },
    { "prompt": "corte de vento circular", "frames": 8 }
  ]
}
```

Payload de sprite:

```json
{
  "prompt": "personagem ninja adolescente, roupa simples",
  "kind": "completo",
  "cols": 4,
  "rows": 4,
  "frameW": 64,
  "frameH": 64,
  "size": "1536x1024",
  "outputFormat": "png"
}
```

Payload batch de sprite:

```json
{
  "size": "1536x1024",
  "outputFormat": "png",
  "sprites": [
    { "prompt": "corpo base neutro", "kind": "base", "cols": 4, "rows": 4, "frameW": 64, "frameH": 64 },
    { "prompt": "cabelo preto espetado", "kind": "cabelo", "cols": 4, "rows": 4, "frameW": 64, "frameH": 64 }
  ]
}
```

Payload de tileset:

```json
{
  "prompt": "tileset top-down de vila ninja com grama, terra, pedra, agua e caminhos",
  "cols": 32,
  "rows": 32,
  "tileSize": 32,
  "outputFormat": "png"
}
```

Payload batch de tileset:

```json
{
  "outputFormat": "png",
  "tilesets": [
    { "prompt": "vila ninja com caminhos de terra e grama", "cols": 32, "rows": 32, "tileSize": 32 },
    { "prompt": "caverna de pedra com agua e pontes", "cols": 48, "rows": 32, "tileSize": 32 }
  ]
}
```

Para encaixar direto na engine, `tileSize` deve ser 32. Os tamanhos aceitos sao
`32x32`, `48x32` ou `32x48` tiles.
