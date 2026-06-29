-- Áudio (substitui o BASS do VB6 por love.audio): música por mapa (stream em
-- loop) + efeitos sonoros (item/npc/spell/anim/recurso). Os nomes vêm dos campos
-- "som"/"música" já existentes nos editores/mapas. Arquivo ausente = silêncio.

local Audio = {
    musicVol = 0.5,
    sfxVol = 0.8,
    muted = false,
    curMusic = nil,   -- nome da faixa atual
    curSource = nil,  -- love.Source da música
    sfxCache = {},    -- [path] = Source (efeitos curtos)
    enabled = true,
}

local MUSIC_DIR = "assets/music/"
local SOUND_DIR = "assets/sound/"
local MUSIC_EXT = { "", ".ogg", ".mp3", ".wav" }
local SOUND_EXT = { "", ".ogg", ".wav", ".mp3" }

-- resolve um arquivo existente tentando as extensões; nil se não achar.
local function resolve(dir, name, exts)
    if not name or name == "" then return nil end
    for _, e in ipairs(exts) do
        local p = dir .. name .. e
        if love.filesystem.getInfo(p) then return p end
    end
    return nil
end

function Audio.init()
    -- nada a pré-carregar; sources são criadas sob demanda
end

function Audio.setMuted(m)
    Audio.muted = m
    if Audio.curSource then Audio.curSource:setVolume(m and 0 or Audio.musicVol) end
end

function Audio.toggleMute()
    Audio.setMuted(not Audio.muted)
    return Audio.muted
end

-- toca a música do mapa (loop). Mesmo nome = não reinicia. "" = para a música.
function Audio.playMusic(name)
    if not Audio.enabled then return end
    name = name or ""
    if name == Audio.curMusic then return end
    Audio.curMusic = name
    if Audio.curSource then Audio.curSource:stop(); Audio.curSource = nil end
    local path = resolve(MUSIC_DIR, name, MUSIC_EXT)
    if not path then return end
    local ok, src = pcall(love.audio.newSource, path, "stream")
    if not ok or not src then return end
    src:setLooping(true)
    src:setVolume(Audio.muted and 0 or Audio.musicVol)
    Audio.curSource = src
    src:play()
end

-- toca um efeito sonoro curto (one-shot). Nome do campo "som".
function Audio.playSound(name)
    if not Audio.enabled or Audio.muted or not name or name == "" then return end
    local path = resolve(SOUND_DIR, name, SOUND_EXT)
    if not path then return end
    local src = Audio.sfxCache[path]
    if not src then
        local ok, s = pcall(love.audio.newSource, path, "static")
        if not ok or not s then return end
        src = s
        Audio.sfxCache[path] = src
    end
    src:stop()
    src:setVolume(Audio.sfxVol)
    src:play()
end

return Audio
