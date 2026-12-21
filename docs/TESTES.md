# Testes

## Testes automáticos

Rode tudo com `npm run testes`. Precisa de PostgreSQL local, configurado em `testes/rodar_testes.sh`.

| Comando | O que prova |
| --- | --- |
| `npm run testes-camadas` | Nenhuma tela, serviço ou regra usa a biblioteca ou a sintaxe de um fornecedor |
| `npm run testes-regras` | As regras puras: nota e arredondamento, nota final, validação, penalização coletiva (sem multiplicar, causadoras, Auto Auditoria, cancelada, última auditoria, nota mínima própria, mês fechado), regra vigente, situação do cronograma e faixas |
| `npm run testes-banco` | Migrations, seed e os 20 grupos de regras e permissões. Depois, 237 auditorias aleatórias (com cancelamentos, duas regras somadas e notas mínimas próprias) e a **equivalência**: o banco calcula exatamente o mesmo que as regras de referência |
| `npm run testes-migracao` | Ida e volta: exporta, cria um banco novo só com a estrutura, importa, recusa a segunda importação, valida linhas, checksums, relacionamentos, fotos e contadores, e repete a equivalência no destino |
| `npm run testes-backup` | Agendamento, falha com aviso e nova tentativa, limite de tentativas, pedido manual, arquivos, histórico, restauração em servidor separado, `restaurar.sh`, destino pasta e rclone |
| `npm run homologacao` | Roteiro de ponta a ponta nas telas, com banco real (réplica local do Supabase), em desktop e celular. Gera `docs/HOMOLOGACAO.md` e `PRINTS_HOMOLOGACAO/`. |
| `python3 testes/ui_playwright.py dist ...` | Todas as telas no celular e no desktop, com uma auditoria completa com fotos (sair e voltar sem perder nada). Falha com qualquer erro de JavaScript. |

O GitHub Actions roda esses testes a cada push. O teste visual roda localmente, porque precisa do Chrome.

### Cobertura do requisito 9 (independência do provedor)

| Item | Onde é testado |
| --- | --- |
| Cadastro de unidades, setores, auditores e usuários | Banco 2, 10, 16, 17, 19; visual (Admin, todas as abas) |
| Criação de cronogramas | Banco 2, 3, 16; visual (Admin > Cronograma, agenda do auditor) |
| Realização de auditorias | Banco 3, 9; visual (fluxo completo com fotos) |
| Cálculo de notas | regras.test + equivalência |
| Aplicação de penalizações | Banco 4–8, 12, 13, 15 + regras.test + equivalência |
| Upload e recuperação de fotografias | Banco 9 (só aceita foto enviada, limite de 20); visual (envio, rascunho, detalhe com fotos); migração (arquivo e tamanho) |
| Geração de relatórios e dashboards | Banco 11, 14; visual (Gestão: 8 abas; Relatórios mensal/anual; Painel público) |
| Controle de permissões | Banco 1, 2, 10, 14, 18, 19, 20 |

**Num provedor novo:**

- a **equivalência** (`testes/regras/equivalencia_banco.mjs`) compara os resultados gravados no banco com as regras de referência. Para um banco que não é PostgreSQL, adapte só a função `sql()` do script, que lê as tabelas;
- o **teste visual** valida o novo adaptador do front sem mudar nada nas telas.

## 15. Roteiro de testes após migração

Faça com um usuário de cada perfil. Marque cada item.

**1. Estrutura e dados**

- [ ] `validar_migracao.mjs` terminou em **MIGRACAO VALIDADA**.
- [ ] `verificar_estrutura.sql` (ou o equivalente) sem FALTA.
- [ ] A equivalência das regras está OK no destino.

**2. Login**

- [ ] Auditor entra com usuário e senha (ou redefine a senha, se as senhas não foram migradas).
- [ ] Leitor entra por e-mail ou conta Microsoft.
- [ ] Usuário desativado não entra.

**3. Auditoria**

- [ ] A agenda do auditor mostra o mês certo.
- [ ] Uma auditoria completa com 3 fotos numa pergunta e 1 Não conforme com observação:
  - fecha a tela e volta, e as fotos continuam;
  - finaliza;
  - a nota e a nota final aparecem.

**4. Fotos antigas**

- [ ] Abra 3 auditorias **anteriores** à migração, de unidades diferentes. As fotos aparecem.

**5. Penalização**

- [ ] Numa unidade de teste, uma Auditoria do Mês de área comum abaixo de 8 aplica −1 às outras áreas do mês.
- [ ] Ao cancelar essa auditoria, a penalização sai.

**6. Cronograma**

- [ ] Agendar, trocar o auditor, reagendar e cancelar.
- [ ] A situação muda (Pendente, Em andamento, Realizada, Atrasada).

**7. Fechamento**

- [ ] Fechar um mês de teste.
- [ ] Ele não aceita auditoria nova.
- [ ] Reabrir como administrador geral.

**8. Gestão**

- [ ] Filtros por unidade, mês, setor e auditor.
- [ ] Os números batem com os de antes da migração para um mês fechado (compare com um print ou CSV tirado antes).

**9. Relatórios**

- [ ] Relatório mensal com fotos.
- [ ] Relatório anual.
- [ ] Exportação CSV.

**10. Painel público**

- [ ] Abre sem login e mostra o andamento.
- [ ] As notas só aparecem nos meses liberados.
- [ ] Nenhum nome de pessoa aparece.

**11. Permissões**

- [ ] O administrador da unidade não vê outras unidades.
- [ ] O perfil Consulta não vê fotos.
- [ ] O leitor não acessa a área Admin.

**12. Registro de ações**

- [ ] Os acessos e alterações feitos neste roteiro aparecem.

Se qualquer item falhar, **não libere**. Use o procedimento de retorno de MIGRACAO.md.
