import 'dotenv/config';
import Fastify from 'fastify';
import cors from '@fastify/cors';
import OpenAI from 'openai';

const host = process.env.HOST || '127.0.0.1';
const port = Number(process.env.PORT || 8787);
const imageModel = process.env.OPENAI_IMAGE_MODEL || 'gpt-image-2';
const configuredBackground = (process.env.OPENAI_IMAGE_BACKGROUND || '').trim();
const imageBackground = configuredBackground === 'none' ? '' : (configuredBackground || 'transparent');

const app = Fastify({ logger: true });
const openai = new OpenAI({ apiKey: process.env.OPENAI_API_KEY });

await app.register(cors, { origin: true });

app.get('/health', async () => ({
  ok: true,
  service: 'ai_services',
  model: imageModel,
  background: imageBackground || null,
}));

function iconPrompt(prompt) {
  return [
    'Create a polished RPG spell icon for a 2D game.',
    'Square composition, centered subject, transparent background when possible.',
    'Readable at 32x32 pixels, high contrast silhouette, no text, no watermark.',
    'Style: clean fantasy anime game icon, strong lighting, crisp edges.',
    `Requested icon: ${prompt}`,
  ].join('\n');
}

function itemPrompt(prompt) {
  return [
    'Create a polished RPG inventory item icon for a 2D game.',
    'Square composition, centered item, transparent background when possible.',
    'Readable at 32x32 pixels, strong silhouette, no text, no watermark.',
    'Style: clean fantasy/anime game item art, crisp edges, consistent light from upper left.',
    'The item should be an object usable in inventory/equipment UI, not a spell effect.',
    `Requested item: ${prompt}`,
  ].join('\n');
}

function guiPrompt(prompt) {
  return [
    'Create a 2D RPG game UI/GUI asset for a game engine.',
    'Design as a reusable interface panel, window, button set, frame, bar, or HUD element according to the request.',
    'No placeholder lorem ipsum, no readable text, no logos, no watermark.',
    'Use transparent background when possible; keep borders and corners crisp and practical for slicing or overlaying.',
    'Style: clean anime RPG interface, dark readable surfaces, restrained ornamentation, high contrast edges.',
    `Requested GUI asset: ${prompt}`,
  ].join('\n');
}

function animationPrompt(prompt, frames) {
  return [
    'Create a 2D RPG spell animation spritesheet for a game engine.',
    `The spritesheet must contain exactly ${frames} animation frames in one single horizontal row.`,
    'Each frame must have equal width and the full image height. No grid lines, no labels, no text, no watermark.',
    'Use a transparent background when possible. Keep the subject centered in each frame.',
    'The motion should read clearly frame by frame, with consistent scale and position.',
    'Style: clean fantasy anime game VFX, crisp edges, readable over a tiled RPG map.',
    `Requested animation: ${prompt}`,
  ].join('\n');
}

function sanitizeCharacterPrompt(prompt) {
  return String(prompt || '')
    .replace(/\b(sem\s+roupa|sem\s+roupas|nu|nua|nude|naked|pelado|pelada)\b/gi, 'base mannequin com body suit neutro')
    .replace(/\b(genital|genitais|orgao\s+sexual|orgaos\s+sexuais|órgão\s+sexual|órgãos\s+sexuais)\b/gi, 'sem detalhes anatomicos')
    .trim();
}

function spritePrompt({ prompt, kind, cols, rows, frameW, frameH }) {
  const assetKind = String(kind || 'complete character').trim();
  const safePrompt = sanitizeCharacterPrompt(prompt);
  const isBase = /base|corpo|body|manequim|mannequin/i.test(assetKind);
  return [
    'Create a raw 2D RPG character sprite sheet for a game engine.',
    `Asset type: ${assetKind}. User request: ${safePrompt}`,
    `The sheet must be a strict grid with ${cols} columns and ${rows} rows.`,
    `Every cell represents one frame and must share the same canvas, same scale, and same foot/pivot position. Target cell size: ${frameW}x${frameH} pixels.`,
    'Rows must use this direction order when applicable: row 1 down/front, row 2 left, row 3 right, row 4 up/back.',
    'Columns must stay compatible across parts: column 1 idle, middle columns walking/in-between motion, last column attack pose when requested.',
    'If the asset type is hair, eyes, clothing, accessory, weapon, movement overlay, or attack overlay, draw only that part/overlay on a transparent background and leave the rest empty.',
    isBase
      ? 'For a base body, draw a non-sexual mannequin/body-template character wearing a plain tight neutral bodysuit. Do not depict nudity, underwear emphasis, nipples, genitals, erotic anatomy, or sexualized features.'
      : 'If the asset type is complete character, draw the full clothed body with clean readable silhouette.',
    'No grid lines, no labels, no text, no watermark. Transparent background when possible.',
    'Pixel-art/anime game style, crisp edges, consistent lighting, all frames aligned so layers can be stacked later.',
  ].join('\n');
}

function tilesetPrompt({ prompt, cols, rows, tileSize }) {
  const width = cols * tileSize;
  const height = rows * tileSize;
  return [
    'Create a 2D top-down RPG tileset atlas for a tile-based game engine.',
    `Canvas: ${width}x${height} pixels. Strict grid: ${cols} columns by ${rows} rows. Each tile is exactly ${tileSize}x${tileSize} pixels.`,
    'Every tile must be aligned to the grid and usable as an individual terrain/object tile.',
    'Do not draw grid lines, labels, numbers, UI, text, logos, or watermarks.',
    'Use transparent background where a tile needs empty space or cutout objects. The top-left tile should be empty transparent/reserved.',
    'Include terrain transitions and reusable tiles when relevant: grass, dirt, stone, water edges, path corners, walls, floors, shadows, props, and decoration variants.',
    'Style: clean anime RPG map tiles, crisp edges, consistent lighting, readable at native 32x32 tile size.',
    `Requested tileset: ${prompt}`,
  ].join('\n');
}

function tilesetCanvasSize(cols, rows, tileSize) {
  const width = cols * tileSize;
  const height = rows * tileSize;
  const size = `${width}x${height}`;
  if (['1024x1024', '1536x1024', '1024x1536'].includes(size)) return size;

  const err = new Error('tileset precisa formar 1024x1024, 1536x1024 ou 1024x1536. Use 32x32, 48x32 ou 32x48 tiles de 32px.');
  err.statusCode = 400;
  throw err;
}

function assertConfigured() {
  if (!process.env.OPENAI_API_KEY) {
    const err = new Error('OPENAI_API_KEY nao configurada.');
    err.statusCode = 500;
    throw err;
  }
}

async function generateImageFromPrompt(prompt, size, outputFormat, request) {
  const params = {
    model: imageModel,
    prompt,
    size,
    output_format: outputFormat,
    quality: 'medium',
  };
  if (imageBackground) params.background = imageBackground;

  let result;
  try {
    result = await openai.images.generate(params);
  } catch (err) {
    if (params.background && err?.status === 400 && err?.param === 'background') {
      request.log.warn({ model: imageModel, background: params.background }, 'background not supported; retrying without it');
      delete params.background;
      result = await openai.images.generate(params);
    } else {
      throw err;
    }
  }

  const item = result.data?.[0];
  const imageBase64 = item?.b64_json || item?.b64Json;
  if (!imageBase64) {
    request.log.error({ result }, 'OpenAI image response without base64 data');
    const err = new Error('Resposta da OpenAI sem imagem base64.');
    err.statusCode = 502;
    throw err;
  }
  const mimeType = `image/${outputFormat}`;
  return {
    imageBase64,
    mimeType,
    dataUrl: `data:${mimeType};base64,${imageBase64}`,
    revisedPrompt: item.revised_prompt || item.revisedPrompt || null,
  };
}

async function generateIconImage(prompt, size, outputFormat, request) {
  if (!prompt) {
    const err = new Error('prompt obrigatorio.');
    err.statusCode = 400;
    throw err;
  }
  return generateImageFromPrompt(iconPrompt(prompt), size, outputFormat, request);
}

async function generateItemImage(prompt, size, outputFormat, request) {
  if (!prompt) {
    const err = new Error('prompt obrigatorio.');
    err.statusCode = 400;
    throw err;
  }
  return generateImageFromPrompt(itemPrompt(prompt), size, outputFormat, request);
}

async function generateGuiImage(prompt, size, outputFormat, request) {
  if (!prompt) {
    const err = new Error('prompt obrigatorio.');
    err.statusCode = 400;
    throw err;
  }
  return generateImageFromPrompt(guiPrompt(prompt), size, outputFormat, request);
}

async function generateAnimationImage(prompt, frames, size, outputFormat, request) {
  if (!prompt) {
    const err = new Error('prompt obrigatorio.');
    err.statusCode = 400;
    throw err;
  }
  const frameCount = Math.max(2, Math.min(12, Number(frames) || 6));
  return generateImageFromPrompt(animationPrompt(prompt, frameCount), size, outputFormat, request);
}

async function generateSpriteImage(item, size, outputFormat, request) {
  const prompt = String(item?.prompt || '').trim();
  if (!prompt) {
    const err = new Error('prompt obrigatorio.');
    err.statusCode = 400;
    throw err;
  }
  const spec = {
    prompt,
    kind: String(item?.kind || 'completo').trim(),
    cols: Math.max(1, Math.min(12, Number(item?.cols) || 4)),
    rows: Math.max(1, Math.min(8, Number(item?.rows) || 4)),
    frameW: Math.max(16, Math.min(256, Number(item?.frameW) || 64)),
    frameH: Math.max(16, Math.min(256, Number(item?.frameH) || 64)),
  };
  return generateImageFromPrompt(spritePrompt(spec), size, outputFormat, request);
}

async function generateTilesetImage(item, outputFormat, request) {
  const prompt = String(item?.prompt || '').trim();
  if (!prompt) {
    const err = new Error('prompt obrigatorio.');
    err.statusCode = 400;
    throw err;
  }
  const spec = {
    prompt,
    cols: Math.max(4, Math.min(64, Number(item?.cols) || 32)),
    rows: Math.max(4, Math.min(64, Number(item?.rows) || 32)),
    tileSize: Math.max(16, Math.min(64, Number(item?.tileSize) || 32)),
  };
  if (spec.tileSize !== 32) {
    const err = new Error('tileSize precisa ser 32 para encaixar no Tileset da engine.');
    err.statusCode = 400;
    throw err;
  }
  const size = tilesetCanvasSize(spec.cols, spec.rows, spec.tileSize);
  return generateImageFromPrompt(tilesetPrompt(spec), size, outputFormat, request);
}

app.post('/icons/generate', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const prompt = String(body.prompt || '').trim();
    const size = String(body.size || '1024x1024');
    const outputFormat = String(body.outputFormat || 'png');
    return await generateIconImage(prompt, size, outputFormat, request);
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar imagem.' });
  }
});

app.post('/icons/generate-batch', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const size = String(body.size || '1024x1024');
    const outputFormat = String(body.outputFormat || 'png');
    const rawIcons = Array.isArray(body.icons) ? body.icons : [];
    const prompts = rawIcons
      .map((item) => String(item?.prompt || '').trim())
      .filter(Boolean);

    if (prompts.length === 0) {
      return reply.code(400).send({ error: 'icons precisa ter pelo menos 1 prompt.' });
    }
    if (prompts.length > 8) {
      return reply.code(400).send({ error: 'limite de 8 icones por lote.' });
    }

    const images = [];
    for (const [index, prompt] of prompts.entries()) {
      const image = await generateIconImage(prompt, size, outputFormat, request);
      images.push({ index, prompt, ...image });
    }
    return { count: images.length, images };
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar lote de imagens.' });
  }
});

app.post('/items/generate', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const prompt = String(body.prompt || '').trim();
    const size = String(body.size || '1024x1024');
    const outputFormat = String(body.outputFormat || 'png');
    return await generateItemImage(prompt, size, outputFormat, request);
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar item.' });
  }
});

app.post('/items/generate-batch', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const size = String(body.size || '1024x1024');
    const outputFormat = String(body.outputFormat || 'png');
    const rawItems = Array.isArray(body.items) ? body.items : [];
    const prompts = rawItems
      .map((item) => String(item?.prompt || '').trim())
      .filter(Boolean);

    if (prompts.length === 0) {
      return reply.code(400).send({ error: 'items precisa ter pelo menos 1 prompt.' });
    }
    if (prompts.length > 8) {
      return reply.code(400).send({ error: 'limite de 8 items por lote.' });
    }

    const images = [];
    for (const [index, prompt] of prompts.entries()) {
      const image = await generateItemImage(prompt, size, outputFormat, request);
      images.push({ index, prompt, ...image });
    }
    return { count: images.length, images };
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar lote de items.' });
  }
});

app.post('/gui/generate', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const prompt = String(body.prompt || '').trim();
    const size = String(body.size || '1536x1024');
    const outputFormat = String(body.outputFormat || 'png');
    return await generateGuiImage(prompt, size, outputFormat, request);
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar GUI.' });
  }
});

app.post('/gui/generate-batch', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const size = String(body.size || '1536x1024');
    const outputFormat = String(body.outputFormat || 'png');
    const rawGui = Array.isArray(body.gui) ? body.gui : [];
    const prompts = rawGui
      .map((item) => String(item?.prompt || '').trim())
      .filter(Boolean);

    if (prompts.length === 0) {
      return reply.code(400).send({ error: 'gui precisa ter pelo menos 1 prompt.' });
    }
    if (prompts.length > 6) {
      return reply.code(400).send({ error: 'limite de 6 imagens de GUI por lote.' });
    }

    const images = [];
    for (const [index, prompt] of prompts.entries()) {
      const image = await generateGuiImage(prompt, size, outputFormat, request);
      images.push({ index, prompt, ...image });
    }
    return { count: images.length, images };
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar lote de GUI.' });
  }
});

app.post('/animations/generate', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const prompt = String(body.prompt || '').trim();
    const frames = Number(body.frames || 6);
    const size = String(body.size || '1536x1024');
    const outputFormat = String(body.outputFormat || 'png');
    return await generateAnimationImage(prompt, frames, size, outputFormat, request);
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar animacao.' });
  }
});

app.post('/animations/generate-batch', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const size = String(body.size || '1536x1024');
    const outputFormat = String(body.outputFormat || 'png');
    const rawAnimations = Array.isArray(body.animations) ? body.animations : [];
    const animations = rawAnimations
      .map((item) => ({
        prompt: String(item?.prompt || '').trim(),
        frames: Math.max(2, Math.min(12, Number(item?.frames) || 6)),
      }))
      .filter((item) => item.prompt);

    if (animations.length === 0) {
      return reply.code(400).send({ error: 'animations precisa ter pelo menos 1 prompt.' });
    }
    if (animations.length > 6) {
      return reply.code(400).send({ error: 'limite de 6 animacoes por lote.' });
    }

    const images = [];
    for (const [index, item] of animations.entries()) {
      const image = await generateAnimationImage(item.prompt, item.frames, size, outputFormat, request);
      images.push({ index, prompt: item.prompt, frames: item.frames, ...image });
    }
    return { count: images.length, images };
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar lote de animacoes.' });
  }
});

app.post('/sprites/generate', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const size = String(body.size || '1536x1024');
    const outputFormat = String(body.outputFormat || 'png');
    return await generateSpriteImage(body, size, outputFormat, request);
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar sprite.' });
  }
});

app.post('/sprites/generate-batch', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const size = String(body.size || '1536x1024');
    const outputFormat = String(body.outputFormat || 'png');
    const rawSprites = Array.isArray(body.sprites) ? body.sprites : [];
    const sprites = rawSprites
      .map((item) => ({
        prompt: String(item?.prompt || '').trim(),
        kind: String(item?.kind || 'completo').trim(),
        cols: Math.max(1, Math.min(12, Number(item?.cols) || 4)),
        rows: Math.max(1, Math.min(8, Number(item?.rows) || 4)),
        frameW: Math.max(16, Math.min(256, Number(item?.frameW) || 64)),
        frameH: Math.max(16, Math.min(256, Number(item?.frameH) || 64)),
      }))
      .filter((item) => item.prompt);

    if (sprites.length === 0) {
      return reply.code(400).send({ error: 'sprites precisa ter pelo menos 1 prompt.' });
    }
    if (sprites.length > 6) {
      return reply.code(400).send({ error: 'limite de 6 sprites por lote.' });
    }

    const images = [];
    for (const [index, item] of sprites.entries()) {
      const image = await generateSpriteImage(item, size, outputFormat, request);
      images.push({ index, ...item, ...image });
    }
    return { count: images.length, images };
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar lote de sprites.' });
  }
});

app.post('/tilesets/generate', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const outputFormat = String(body.outputFormat || 'png');
    return await generateTilesetImage(body, outputFormat, request);
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar tileset.' });
  }
});

app.post('/tilesets/generate-batch', async (request, reply) => {
  try {
    assertConfigured();
    const body = request.body || {};
    const outputFormat = String(body.outputFormat || 'png');
    const rawTilesets = Array.isArray(body.tilesets) ? body.tilesets : [];
    const tilesets = rawTilesets
      .map((item) => ({
        prompt: String(item?.prompt || '').trim(),
        cols: Math.max(4, Math.min(64, Number(item?.cols) || 32)),
        rows: Math.max(4, Math.min(64, Number(item?.rows) || 32)),
        tileSize: Math.max(16, Math.min(64, Number(item?.tileSize) || 32)),
      }))
      .filter((item) => item.prompt);

    if (tilesets.length === 0) {
      return reply.code(400).send({ error: 'tilesets precisa ter pelo menos 1 prompt.' });
    }
    if (tilesets.length > 4) {
      return reply.code(400).send({ error: 'limite de 4 tilesets por lote.' });
    }

    const images = [];
    for (const [index, item] of tilesets.entries()) {
      const image = await generateTilesetImage(item, outputFormat, request);
      images.push({ index, ...item, ...image });
    }
    return { count: images.length, images };
  } catch (err) {
    request.log.error(err);
    return reply.code(err.statusCode || 500).send({ error: err.message || 'Erro ao gerar lote de tilesets.' });
  }
});

try {
  await app.listen({ host, port });
} catch (err) {
  app.log.error(err);
  process.exit(1);
}
