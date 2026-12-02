# Anotador de Tela para macOS — prévia 0.1.0

Versão nativa AppKit/SwiftUI com ScreenCaptureKit. Requer macOS 14 Sonoma ou superior. Um único `.app` universal inclui Intel `x86_64` e Apple Silicon `arm64`.

## Instalar

Extraia `Anotador-macOS-universal.zip`, mova **Anotador de Tela.app** para Aplicativos e abra. Ele aparece na barra de menus. A assinatura local é ad hoc, sem Developer ID nem notarização; se bloqueado, use **Privacidade e Segurança → Abrir Mesmo Assim**, sem desativar o Gatekeeper.

Para salvar capturas ou gravar, autorize o aplicativo em **Privacidade e Segurança → Gravação de Tela** (o nome pode incluir áudio do sistema em versões novas do macOS) e reabra o app se solicitado. Desenhar sobre a tela não exige ler seu conteúdo.

## Usar

- Barra flutuante: caneta, seta, retângulo, texto, borracha, cor, espessura, desfazer e limpar.
- Desenhe no monitor desejado para selecioná-lo. Cada monitor mantém suas próprias marcas e histórico de desfazer.
- **Pausar** deixa as marcas visíveis e permite clicar nos aplicativos por baixo. **Esc** pausa; outro Esc com o desenho pausado só terá efeito se a janela continuar com foco. O menu permite recuperar a barra.
- **Área** seleciona um recorte no monitor ativo; **Tela inteira** remove o recorte. O enquadramento de vídeo é fixado ao iniciar a gravação.
- **Salvar PNG** grava em `~/Pictures/Anotador`; **Salvar…** escolhe o destino e **Copiar** coloca PNG na área de transferência.
- **Gravar** salva MP4/H.264 a 15 fps, sem áudio, em `~/Movies/Anotador`. As anotações visíveis são capturadas; a barra de ferramentas é excluída. **Parar gravação** finaliza o arquivo antes de revelá-lo no Finder.
- **Lens** captura sem as marcas, solicita confirmação e abre uma página local no navegador. Clique em **Pesquisar no Google Lens** para enviar a imagem ao Google. O resultado depende da disponibilidade do serviço e do suporte do navegador ao formulário. As páginas temporárias são apagadas ao encerrar normalmente.

| Atalho global | Ação |
| --- | --- |
| ⌘⌥A | Ativar / pausar desenho |
| ⌘⌥H | Ocultar / mostrar marcas |
| ⌘⌥S | Salvar PNG |
| ⌘⌥R | Iniciar / parar vídeo |

Os atalhos dependem de não estarem reservados por outro aplicativo. Nessa situação, use a barra ou o menu.

## Desenvolver

```sh
bash macOS/build.sh
"macOS/dist/Anotador de Tela.app/Contents/MacOS/Anotador" --self-test
```

O build requer Xcode e Command Line Tools. Compila ambas as arquiteturas, assina localmente, verifica o pacote e roda teste de geometria/borracha. `SIGN_IDENTITY` aceita uma identidade do Keychain; a notarização é uma etapa separada, com as credenciais do proprietário.

## Limites desta prévia

Compilação e autoteste não validam captura ou gravação real. Ainda é necessário verificar as permissões, monitores com escalas diferentes, Spaces/tela cheia, estabilidade da gravação, desenho, clipboard e Lens em uso real, incluindo Mac Intel físico e o macOS mínimo. Mudanças na configuração de monitores durante gravação exigem encerrar o vídeo e reabrir o aplicativo. Esta edição não tem a opção de iniciar com o sistema presente no Windows.

Referência técnica: [ScreenCaptureKit da Apple](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos).
