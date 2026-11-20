# Foresee

Gestão para lojas de moda: vendas (caixa), produtos com grade de tamanho e cor, estoque, clientes, despesas e lucro.
Feito para várias lojas: cada loja cria a própria conta e só enxerga os próprios dados.

- **App:** arquivos desta pasta (HTML + JS, sem build). Publicado pelo GitHub Pages.
- **Banco e login:** Supabase. A estrutura completa está em `supabase/schema.sql` (pode rodar de novo no SQL Editor do Supabase sem perder dados).
- **Segurança:** a chave em `config.js` é a chave pública do Supabase. Quem protege os dados são as regras do banco (Row Level Security): cada pessoa só vê a loja em que é dono ou equipe.
  - O custo das peças e o lucro só saem do banco para o dono (gerente e vendedor não conseguem ler nem pela API).
  - Código de convite: 10 tentativas erradas por hora por conta.
  - A página tem Content-Security-Policy, a biblioteca do Supabase é conferida pelo hash (SRI) e o app não funciona dentro de outro site.
  - Nenhuma chave secreta fica neste repositório (ele é público, com todo o histórico).

## Papéis

- **Dono:** tudo, inclusive custo, lucro, despesas, cancelar venda e convidar a equipe.
- **Gerente:** vê o Início, todas as vendas, produtos, estoque e clientes; cadastra produtos e edita vendas. Não vê custo, lucro nem despesas.
- **Vendedor:** vende, cadastra clientes e vê só as próprias vendas e comissão.

## Atualizar o app

Troque o número da versão em `index.html`, `config.js` e `sw.js` (ex.: 1.0.0 → 1.0.1) para o celular baixar a versão nova.
