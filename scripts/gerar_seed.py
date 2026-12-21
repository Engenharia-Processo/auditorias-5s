"""
Gera supabase/seed.sql a partir das planilhas "Check_List_Padronizado_-_*.xlsx".

Uso:
    pip install openpyxl
    python scripts/gerar_seed.py caminho/da/pasta/dos/checklists

Le, de cada planilha:
  - aba 1: secoes (linhas com "N/A" na 2a coluna) e perguntas (linhas numeradas)
  - aba "Listas": unidades e setores de cada unidade
"""
import glob
import os
import re
import sys
import unicodedata

import openpyxl

UNIDADES = [  # codigo, nome (ordem define o id: 1, 2, 3...)
    ("MATRIZ", "Matriz"),
    ("FABRIL", "Unidade Fabril"),
    ("CMS", "Centro de Montagem Sul"),
]

INSTRUCAO_COLABORADOR = (
    "Inspecionar com um colaborador do setor que não esteja acompanhando a auditoria "
    "(se possível, um colaborador diferente para cada item)."
)


def slug(texto):
    t = unicodedata.normalize("NFKD", texto).encode("ascii", "ignore").decode()
    t = re.sub(r"[^a-z0-9]+", "_", t.lower()).strip("_")
    return t[:40]


# Classificacao inicial pelo tipo de checklist (ajustavel depois na tela Admin)
def classificacao(codigo):
    if codigo in ("banheiros_e_vestiarios", "copas_refeitorios_e_descanso", "salas_de_reuniao_e_treinamento"):
        return "Áreas Comuns"
    if codigo == "areas_administrativas":
        return "Áreas de Suporte"
    return "Áreas Operacionais"


def q(valor):
    if valor is None:
        return "null"
    return "'" + str(valor).replace("'", "''") + "'"


def ler_planilha(caminho):
    wb = openpyxl.load_workbook(caminho, data_only=True)
    ws = wb.worksheets[0]
    titulo = None
    secao = None
    perguntas = []
    for linha in ws.iter_rows(values_only=True):
        valores = [c for c in linha if c is not None and str(c).strip() != ""]
        if not valores:
            continue
        primeiro = valores[0]
        if titulo is None and isinstance(primeiro, str) and primeiro.upper().startswith("CHECK LIST 5S"):
            titulo = primeiro.split("-", 1)[1].strip()
            continue
        if len(valores) >= 2 and valores[1] == "N/A":
            secao = str(primeiro).strip().capitalize()
            continue
        if isinstance(primeiro, int) and secao and len(valores) >= 2 and isinstance(valores[1], str):
            texto = " ".join(valores[1].split())
            instrucao = None
            if texto.endswith("(*)"):
                texto = texto[:-3].strip()
                instrucao = INSTRUCAO_COLABORADOR
            perguntas.append((secao, primeiro, texto, instrucao))

    setores = []
    if "Listas" in wb.sheetnames:
        for linha in wb["Listas"].iter_rows(min_row=2, values_only=True):
            if len(linha) >= 4 and linha[2] and linha[3]:
                setores.append((str(linha[2]).strip(), " ".join(str(linha[3]).split())))
    nome = " ".join(titulo.title().split()) if titulo else os.path.basename(caminho)
    nome = nome.replace(" E ", " e ").replace(" De ", " de ")
    return nome, perguntas, setores


def main(pasta):
    arquivos = sorted(glob.glob(os.path.join(pasta, "*.xlsx")))
    if not arquivos:
        sys.exit(f"Nenhuma planilha .xlsx em {pasta}")

    nomes_unidades = {nome: i + 1 for i, (_, nome) in enumerate(UNIDADES)}
    linhas = [
        "-- Gerado por scripts/gerar_seed.py. Nao edite a mao: rode o script de novo.",
        "begin;",
        "",
        "-- Unidades",
    ]
    for codigo, nome in UNIDADES:
        linhas.append(
            f"insert into public.unidades (codigo, nome) values ({q(codigo)}, {q(nome)}) "
            "on conflict (codigo) do nothing;"
        )

    total_perguntas = 0
    total_setores = 0
    for arq in arquivos:
        nome, perguntas, setores = ler_planilha(arq)
        codigo = slug(nome)
        linhas += ["", f"-- Checklist: {nome} ({len(perguntas)} perguntas)"]
        for secao, ordem, texto, instrucao in perguntas:
            linhas.append(
                "insert into public.perguntas (checklist, checklist_nome, secao, ordem, texto, instrucao) "
                f"values ({q(codigo)}, {q(nome)}, {q(secao)}, {ordem}, {q(texto)}, {q(instrucao)});"
            )
        total_perguntas += len(perguntas)
        for unidade, setor in setores:
            if unidade not in nomes_unidades:
                print(f"AVISO: unidade desconhecida '{unidade}' em {os.path.basename(arq)}", file=sys.stderr)
                continue
            linhas.append(
                "insert into public.setores (unidade_id, nome, checklist, classificacao) "
                f"select u.id, {q(setor)}, {q(codigo)}, {q(classificacao(codigo))} from public.unidades u where u.nome = {q(unidade)} "
                "on conflict (unidade_id, nome) do nothing;"
            )
        total_setores += len(setores)

    linhas += ["", "commit;", ""]
    destino = os.path.join(os.path.dirname(__file__), "..", "supabase", "seed.sql")
    with open(destino, "w", encoding="utf-8") as f:
        f.write("\n".join(linhas))
    print(f"OK: {len(arquivos)} checklists, {total_perguntas} perguntas, {total_setores} setores -> {os.path.normpath(destino)}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "checklists")
