-- Flag central de build. O EMPACOTADOR (tools/build) sobrescreve este arquivo
-- com `return { GAME = true }` na build de jogador: sem editores, sem INSERT,
-- sem comandos de admin no chat (a barreira REAL continua sendo o servidor,
-- que gateia tudo por requireAccess — isto aqui é experiência de jogo final).
return { GAME = false }
