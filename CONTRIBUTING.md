# Como contribuir

Obrigado por querer ajudar! Vale tudo: contar um problema, sugerir uma ideia, melhorar um texto ou mandar código.

## Contar um problema ou uma ideia

Abra uma [issue](https://github.com/technologyservicesia-center/trupe/issues). Para um problema, conte o que você fez, o que esperava e o que aconteceu, com a versão do macOS. Uma foto da tela ajuda muito. Antes de mandar, esconda senhas, nomes de clientes e caminhos com o seu nome.

Achou uma falha de segurança? Não conte os detalhes em público: abra uma issue dizendo só que precisa de um contato reservado.

## Mandar código

1. Faça um fork e crie um ramo com um nome curto.
2. Para mudanças grandes, abra uma issue antes, para combinarmos o caminho.
3. Leia o [CLAUDE.md](CLAUDE.md): são as regras técnicas do projeto, para gente e para o Claude Code.
4. Toda mudança de comportamento vem com teste.
5. Rode os testes e abra o pull request contando o que mudou e por quê. Se mexeu numa tela, junte uma foto no tema escuro e outra no claro.

## Preparar o Mac

Você precisa de um Mac com chip Apple, macOS 15 ou mais novo e o Xcode com Swift 6.

```bash
swift build --build-tests && swift test --skip-build
```

A bateria tem testes de tela, que abrem janelas invisíveis, e outros que medem tempo. Num Mac ocupado alguns podem passar do prazo: rode de novo só o que falhou, com `swift test --skip-build --filter NomeDoTeste`. Com a tela do Mac apagada, alguns são pulados.

```bash
scripts/montar-app.sh
```

O app sai em `dist/Trupe.app`. `scripts/montar-app.sh demo` gera uma demonstração com dados inventados.

As fotos da página saem de `Tests/PainelAppTests/PaginaTestes.swift`, também com dados inventados:

```bash
PAGINA="$PWD/docs/fotos" swift test --skip-build --filter pagina
```

## O jeito da Trupe

- Código, textos e nomes em português.
- Nada é apagado de vez, publicado ou enviado a outra pessoa sem um sim. O que vai para o Claude está contado no README: mudou isso, mude lá também.
- Senhas nunca vão para arquivo, registro ou linha de comando.
- As cores vêm de `Tema`, e as telas funcionam nos dois temas.
- As janelinhas são as da Trupe, não as do macOS.

Ao contribuir, você concorda que o seu código saia com a [licença MIT](LICENSE) do projeto.
