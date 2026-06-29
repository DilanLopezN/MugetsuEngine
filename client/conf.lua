function love.conf(t)
    t.title = "Mugetsu — Map Editor"
    -- diretório de save estável: sem isso, love.filesystem.write (import/export de
    -- sprite) não persiste entre reinícios.
    t.identity = "mugetsu"
    t.version = "11.5"
    t.window.width = 1500
    t.window.height = 850
    t.window.resizable = true
    t.window.minwidth = 1024
    t.window.minheight = 640
    t.console = false
end
