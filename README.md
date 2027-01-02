<p align="center">
  <img src="docs/fotos/abertura.gif" alt="A abertura da Trupe: o bichinho entra, ganha a cartola e o elenco aparece" width="100%">
</p>

<h1 align="center">Trupe</h1>

<p align="center">
  <b>Uma equipe inteira de agentes no seu Mac.</b><br>
  Converse com o Claude Code em canais, programe, crie posts,<br>agende tarefas e limpe o computador, tudo num app só.
</p>

<p align="center">
  <a href="https://github.com/technologyservicesia-center/trupe/releases/latest/download/Trupe.zip"><b>⬇ Baixar para Mac</b></a> ·
  <a href="#as-salas">Ver as salas</a> ·
  <a href="#como-instalar">Como instalar</a> ·
  <a href="#contribua">Contribuir</a> ·
  <a href="#apoie">Apoiar</a>
</p>

<p align="center">
  De graça · Código aberto · Em português · macOS 15 ou mais novo, com chip Apple
</p>

![Uma conversa na Trupe: a pessoa pede um conserto, o Claude mostra os passos e pede permissão antes de rodar um comando](docs/fotos/conversa.png)

## O que é

A Trupe é um app de Mac que dá uma casa para o [Claude Code](https://code.claude.com/docs), o agente da Anthropic que lê, escreve e roda coisas no computador. Em vez de um terminal, você tem conversas organizadas em canais, cada uma com o seu projeto, o seu agente e o seu personagem.

Você escreve o que quer em português. A Trupe indica quem faz melhor, mostra cada passo e pergunta antes de mexer no que importa. Dá para usar sem saber programar. E, para quem programa, tem editor, terminal, Git, containers, banco de dados e rotas de API no mesmo lugar.

### Em três passos

1. **Conte o que você precisa.** Clique em **Novo canal** e escreva o pedido. Dá para juntar PDF, imagem e outros arquivos.
2. **Confirme quem vai fazer.** A Trupe sugere um agente, um canal já aberto ou um agente novo, feito para o seu projeto.
3. **Acompanhe.** Você vê o que foi lido, mudado e testado, responde às permissões e recebe um aviso quando termina.

## As salas

### World: a equipe trabalhando

![O prédio da Trupe, com os personagens no escritório, na cozinha e na recepção](docs/fotos/world.png)

Um prédio em pixel art mostra quem está trabalhando, quem espera a sua resposta e quem está de folga. Nas datas festivas, o prédio e os personagens se enfeitam.

### Código: do editor ao terminal

![A sala Código com a árvore de arquivos, o editor e o terminal](docs/fotos/codigo.png)

Abra um projeto e tenha a árvore de arquivos, um editor com abas, cores e busca, e um terminal de verdade. No alto aparece só o que o projeto tem:

<table>
  <tr>
    <td width="50%"><img src="docs/fotos/git.png" alt="Git: os arquivos que mudaram e a diferença linha a linha"><br><b>Git.</b> O que mudou linha a linha, versões, ramos, pull requests e verificações do GitHub.</td>
    <td width="50%"><img src="docs/fotos/containers.png" alt="Containers: serviços do projeto e os registros"><br><b>Containers.</b> Suba, pare e reinicie os serviços do Compose e leia os registros ao vivo.</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/fotos/banco.png" alt="Banco de dados: a tabela de pedidos"><br><b>Banco de dados.</b> Veja e mude linhas em SQLite, Postgres e MySQL. Antes de mudar, a Trupe pergunta.</td>
    <td width="50%"><img src="docs/fotos/rotas.png" alt="Rotas de API: a resposta de uma rota"><br><b>Rotas de API.</b> A lista das rotas do projeto, com um botão para rodar e ver a resposta.</td>
  </tr>
</table>

### Marketing: vídeo, carrossel e post

![A sala Marketing com modelos de carrossel e o pedido ao lado](docs/fotos/marketing.png)

Escolha um modelo, envie um arquivo ou cole um link como referência, conte o que quer e receba a peça pronta para baixar. Um ajuste cria a versão nova e tira a antiga do caminho.

### Tarefas agendadas e Faxina

<table>
  <tr>
    <td width="50%"><img src="docs/fotos/tarefas.png" alt="A lista de tarefas agendadas"><br><b>Tarefas agendadas.</b> Pedidos que a Trupe faz sozinha, de hora em hora, todo dia ou toda semana, com o app aberto e o Mac acordado.</td>
    <td width="50%"><img src="docs/fotos/faxina.png" alt="A Faxina com o que dá para tirar do Mac"><br><b>Faxina.</b> Acha temporários, sobras de projetos e instaladores esquecidos. Nada sai sem o seu ok, e os arquivos vão para a Lixeira.</td>
  </tr>
</table>

### E mais

- **Suas conversas de antes:** a Trupe traz as conversas do app do Claude, do terminal e do VS Code, separadas por assunto. As originais não mudam.
- **Cérebro e acessos:** as suas notas e regras fixas, e as senhas no Keychain do macOS.
- **Chrome:** com a extensão Claude in Chrome, o Claude usa o seu navegador, e você libera site por site.
- **Avisos:** uma faixa com o personagem da conversa quando ela termina ou precisa de você.
- **Tema claro ou escuro**, e salas que dá para desligar nas Configurações.

![A mesma conversa no tema claro](docs/fotos/tema-claro.png)

Quer cada detalhe? Está em [docs/detalhes.md](docs/detalhes.md).

## Você no controle

- **Perguntar antes** é o normal: antes de mudar um arquivo ou rodar um comando que mexe em algo, o Claude mostra o pedido inteiro num cartão e espera o seu sim. Leituras no projeto e o que você já liberou no Claude Code passam direto.
- **Aprovar direto** é opcional: ele vai fazendo e pergunta antes dos comandos comuns de apagar, publicar ou enviar.
- **A Trupe não tem servidor.** As conversas e os ajustes ficam no seu Mac. O que você escreve ou junta, e o que o Claude lê para trabalhar, vai para a Anthropic pelo Claude Code, com a sua conta.
- **As conversas antigas são separadas pelo Claude.** Ao abrir com a conta conectada, a Trupe envia a ele o título, o nome da pasta e até cinco trechos curtos de cada conversa que ainda não conhece, para juntar por assunto. As senhas que ela reconhece saem escondidas.
- **O login é do próprio Claude Code.** A Trupe não vê nem guarda a sua senha do Claude.
- **As suas senhas** ficam no Keychain e só entram na conversa que você escolher. Nela, o Claude consegue usar e ler o valor.

## Como instalar

**Você precisa de:**

- Mac com chip Apple (M1 ou mais novo) e macOS 15 ou mais novo;
- uma conta do Claude que dê acesso ao Claude Code. O uso é cobrado ou descontado na sua conta;
- internet na primeira vez: a Trupe instala o Claude Code pelo instalador oficial da Anthropic e, com o Marketing ligado, os programas de vídeo.

**Passo a passo:**

1. [Baixe o `Trupe.zip`](https://github.com/technologyservicesia-center/trupe/releases/latest/download/Trupe.zip), abra o arquivo e arraste a Trupe para a pasta Aplicativos.
2. Abra a Trupe. O macOS vai dizer que não conseguiu verificar o app. Feche o aviso.
3. Vá em **Ajustes do Sistema › Privacidade e Segurança**, desça até **Segurança** e clique em **Abrir Mesmo Assim**.
4. Confirme com a senha do Mac. Isso só acontece na primeira vez de cada versão.

O aviso aparece porque a Trupe ainda não tem a assinatura paga da Apple. Se preferir, leia o código e monte o app você mesmo.

## Montar do código

Com o Xcode instalado:

```bash
git clone https://github.com/technologyservicesia-center/trupe.git
```
```bash
cd trupe && scripts/montar-app.sh
```

O app sai em `dist/Trupe.app`. Ele é feito em Swift e SwiftUI, e a única dependência direta é o [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), que faz o terminal.

| Pasta | O que tem |
| --- | --- |
| `Sources/PainelCore` | A conversa com o Claude Code, as permissões, Git, containers, bancos, rotas, faxina e senhas |
| `Sources/PainelApp` | As telas, o pixel art e as animações |
| `Tests` | Os testes dos dois e um Claude de mentira, para testar sem gastar uso |

## Contribua

A Trupe é aberta, e toda ajuda é bem-vinda: um problema que você achou, uma ideia, um texto melhor, uma tradução ou código. Comece pelo [guia de contribuição](CONTRIBUTING.md) ou abra uma [issue](https://github.com/technologyservicesia-center/trupe/issues).

## Apoie

A Trupe é de graça e continua igual para quem não doa. Se ela ajuda você, mande um Pix do valor que quiser: aponte o app do banco para o código.

<p align="center">
  <img src="docs/fotos/doacao.png" alt="QR code do Pix para apoiar a Trupe" width="640">
</p>

## Licença e aviso

O código sai com a [licença MIT](LICENSE): pode usar, mudar e distribuir, mantendo o aviso da licença. O app é oferecido como está, sem garantia.

A Trupe é um projeto independente. Ela abre o Claude Code, mas não é um produto da Anthropic, nem tem apoio ou parceria dela. Claude e Claude Code são marcas da Anthropic.
