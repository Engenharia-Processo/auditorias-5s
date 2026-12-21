# Implantação para os testes reais (fase de validação operacional)

Siga na ordem. Cada passo diz como conferir se deu certo. Os itens marcados **NÃO TESTADO** na homologação (HOMOLOGACAO.md) são conferidos aqui, no ambiente real.

## 0. Antes de começar

- **Contas genéricas:** use contas de desenvolvimento e testes (GitHub, Supabase, Vercel) em nome da TI, não pessoais.
- **Senhas:** nenhuma senha, chave ou token vai para o código, para o chat ou para planilhas. Tudo fica nas variáveis de ambiente e nos segredos de cada serviço.
- **Mascote:** quando tiver a imagem oficial do leão, coloque-a em `web/img/leao.png`.

## 1. Endereço de acesso

1. **GitHub:** crie um repositório **privado** e suba o projeto (VERSOES.md: `git push` da `main`, da branch `arquitetura-modular` e das tags). Abra o pull request da branch `arquitetura-modular` e faça o merge após a revisão.
2. **Supabase:** crie o projeto (região São Paulo) e siga o README, passos 1 a 4. Isso inclui:
   - rodar todas as migrations (01 a 09) e o seed;
   - rodar `verificar_estrutura.sql`, que precisa estar todo OK;
   - publicar a função `gerenciar-usuario`.

   **Identificação do projeto:** anote o *Project ref* (a parte `xxxx` de `https://xxxx.supabase.co`). Ele é a identificação pedida na entrega.
3. **Vercel:** importe o repositório e cadastre `DATABASE_URL` e `DATABASE_PUBLIC_KEY`. Em `vercel.json`, troque `*.supabase.co` pelo endereço do seu projeto, se quiser restringir mais. O build confere isso.

   **O endereço de acesso é a URL que a Vercel mostrar** (ex.: `https://auditorias-5s-hennings.vercel.app`). Se quiser um domínio próprio da Hennings, configure em Vercel > Domains.
4. **Backup:** configure os segredos do backup no GitHub (BACKUP.md):
   - `BACKUP_DATABASE_URL`;
   - `BACKUP_DESTINO` e `RCLONE_CONF` (pasta do SharePoint ou do servidor);
   - `SUPABASE_URL` e `SUPABASE_SERVICE_ROLE_KEY`;
   - `BACKUP_WEBHOOK_URL` (canal do Teams).

## 2. Primeiro acesso

1. Crie o primeiro administrador pelo SQL do README, passo 3.
2. Abra o endereço da Vercel **no computador (Chrome e Edge) e no celular (Android e iPhone)** e entre com o usuário e a senha definidos.
3. Confira os itens que ficaram NÃO TESTADOS na homologação:
   - [ ] **Edge:** login, cadastros, auditoria, gestão e relatórios.
   - [ ] **iPhone (Safari):** login, auditoria e o botão **Tirar foto**, que deve abrir a câmera.
   - [ ] **Android:** o botão **Tirar foto** abre a câmera e a foto entra na pergunta.
   - [ ] **Conta Microsoft / link por e-mail**, se ativados no Supabase.

## 3. Usuários de teste

Admin > Usuários > **Novo usuário**. O app mostra uma senha temporária uma única vez. Entregue à pessoa; ela cria a própria senha no primeiro acesso.

Para a validação, crie:

| Perfil | Para quê |
| --- | --- |
| 1 administrador da unidade por unidade piloto | Montar o cronograma e fechar o mês |
| 2 ou 3 auditores | Login no formato nome + crachá, ex.: `joao1234` |
| 1 leitor (responsável da área) por unidade | Acompanhar as notas da própria unidade |
| 1 usuário de consulta | Acompanhamento geral, sem fotos |

Desativar mantém o histórico. **Redefinir senha** gera uma nova senha temporária.

## 4. Unidades

As unidades Matriz, Unidade Fabril e Centro de Montagem Sul já vêm do seed.

- **Nova unidade:** Admin > Unidades > Código e Nome > **Cadastrar**. Ela já nasce com a regra padrão de penalização (nota mínima 8, perde 1 ponto). Ajuste em Admin > Parâmetros, se precisar.

## 5. Setores

Admin > Setores > escolha a unidade > **+ Novo setor**. Informe:

- nome;
- **classificação** (Áreas de Suporte, Comuns ou Operacionais);
- **checklist**;
- responsável padrão;
- se participa da penalização.

Setor classificado como **Áreas Comuns** aparece sozinho em Admin > Áreas comuns, onde pode ter nota mínima própria.

## 6. Auditores

- O auditor é criado junto com o usuário, na opção "Criar auditor com este nome".
- Para incluir ou tirar unidades autorizadas, use Admin > Auditores > **Editar**.
- O auditor só consegue auditar nas unidades marcadas.

## 7. Primeiro cronograma

1. Abra Admin > Cronograma, escolha a unidade e o mês.
2. Clique em **Programar N setor(es) sem agenda** e defina o dia e o auditor.
3. Ajuste na lista com **Alterar**: data, auditor ou cancelamento (com motivo).
4. Cada mês tem seu próprio cronograma: trocar o auditor de um mês não altera os anteriores.

## 8. Primeira auditoria

1. **Entrar:** o auditor entra pelo celular e escolhe a unidade.
2. **Abrir:** em **Minha agenda**, toca no setor.
3. **Responder:** marca todas as perguntas. Em cada uma pode escrever observação e anexar até 20 fotos (**Tirar foto** ou **Galeria**). Não conforme exige foto ou observação.
4. **Se algo interromper:** sem sinal ou se fechar o app, nada se perde. Basta voltar ao setor e tocar em **Continuar auditoria em andamento**.
5. **Finalizar:** a tela mostra a nota, as penalizações e a nota final.

## 9. Consultar as notas

**Gestão** tem filtros por unidade, ano, mês, período, setor, classificação, auditor, tipo e situação, e as análises:

- visão geral;
- notas setoriais;
- semestres;
- auditores;
- conformidade;
- recorrência;
- penalizações;
- histórico (com exportação para Excel).

## 10. Painel público

- **Endereço:** `<endereço>/publico.html`. Abre sem login e pode ser deixado numa TV.
- **Antes da liberação:** mostra o andamento (programadas, realizadas, setores auditados e pendentes).
- **Notas:** aparecem só depois de Admin > Fechamento do mês > **Liberar notas** (ou ao fechar o mês com a opção marcada).

## 11. Relatórios

Em **Relatórios**, escolha Mensal (com fotos), Semestral ou Anual, a unidade e o tipo, e clique em **Gerar relatório**. Para PDF, use Imprimir > Salvar como PDF.

## 12. Backups

1. Abra Admin > Backups e clique em **Executar backup agora**. Em até 1 hora, o histórico mostra:
   - os arquivos `.dump`, `.sql` e `.zip`, como **Concluído**;
   - o **Teste de restauração** concluído.
2. Abra o destino (SharePoint ou servidor) e confira se a pasta `AUDITORIAS_5S/...` está lá.
3. Confira que o próximo backup aparece como dia 1, às 03h.
4. **Antes de liberar o ambiente para os usuários**, faça esse backup completo da estrutura e dos dados de teste.

## Uso de dados reais, permissões e responsabilidades na validação

- **Comece com uma unidade piloto e um mês.** Ao final, compare as notas do app com o controle atual (Power Apps ou planilha) antes de ampliar.
- **Dados de teste x reais:**
  - antes da operação real, cancele em Admin > Auditorias (com motivo) as auditorias de teste ou reinicie o projeto;
  - não misture testes com dados reais no mesmo mês;
  - feche o mês de teste para que ele não altere notas.
- **Fotos:** só fotos do processo 5S, sem pessoas identificáveis, documentos ou telas com dados sensíveis.
- **Acessos:**
  - dê a cada pessoa o perfil mínimo de que precisa;
  - administrador geral só para a coordenação do 5S;
  - desative quem sair do processo (o histórico fica).
- **Responsabilidades:**
  - **coordenação 5S:** cadastros, cronograma e fechamento do mês;
  - **TI:** contas, segredos, backup e acompanhamento dos avisos de falha;
  - **auditores:** registro fiel e fotos;
  - **gestores:** acompanhamento e tratamento das não conformidades.
- **Mudanças:** toda alteração de regra ou de estrutura entra por pull request, com os testes passando e backup feito antes (VERSOES.md).
- **Problemas:** anote a tela, o horário e o usuário. O Admin > Registro de ações ajuda a rastrear.
