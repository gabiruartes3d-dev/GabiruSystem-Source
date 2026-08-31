from __future__ import annotations

from datetime import date
from pathlib import Path

from docx import Document
from docx.enum.section import WD_SECTION
from docx.enum.table import WD_CELL_VERTICAL_ALIGNMENT, WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_BREAK, WD_LINE_SPACING
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Inches, Pt, RGBColor


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "artifacts" / "Cronograma_de_Evolucao_GabiruSystem.docx"
LOGO = ROOT / "Frontend" / "assets" / "brand_logo.png"

# Preset: compact_reference_guide.
# Named brand overrides used consistently for the GabiruSystem identity.
NAVY = "0B2545"
BLUE = "2E74B5"
DARK_BLUE = "1F4D78"
GOLD = "F0B429"
LIGHT_BLUE = "E8EEF5"
LIGHT_GRAY = "F2F4F7"
CALLOUT = "F4F6F9"
WHITE = "FFFFFF"
INK = "202A35"
MUTED = "5E6B78"
GREEN = "2E7D32"
RED = "9B1C1C"


def set_cell_shading(cell, fill: str) -> None:
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = tc_pr.find(qn("w:shd"))
    if shd is None:
        shd = OxmlElement("w:shd")
        tc_pr.append(shd)
    shd.set(qn("w:fill"), fill)


def set_cell_margins(cell, top=100, start=120, bottom=100, end=120) -> None:
    tc = cell._tc
    tc_pr = tc.get_or_add_tcPr()
    tc_mar = tc_pr.first_child_found_in("w:tcMar")
    if tc_mar is None:
        tc_mar = OxmlElement("w:tcMar")
        tc_pr.append(tc_mar)
    for side, value in (("top", top), ("start", start), ("bottom", bottom), ("end", end)):
        node = tc_mar.find(qn(f"w:{side}"))
        if node is None:
            node = OxmlElement(f"w:{side}")
            tc_mar.append(node)
        node.set(qn("w:w"), str(value))
        node.set(qn("w:type"), "dxa")


def set_repeat_table_header(row) -> None:
    tr_pr = row._tr.get_or_add_trPr()
    tbl_header = OxmlElement("w:tblHeader")
    tbl_header.set(qn("w:val"), "true")
    tr_pr.append(tbl_header)


def set_cant_split_row(row) -> None:
    tr_pr = row._tr.get_or_add_trPr()
    cant_split = tr_pr.find(qn("w:cantSplit"))
    if cant_split is None:
        cant_split = OxmlElement("w:cantSplit")
        tr_pr.append(cant_split)


def set_table_geometry(table, widths_dxa: list[int], indent_dxa: int = 120) -> None:
    table.alignment = WD_TABLE_ALIGNMENT.LEFT
    table.autofit = False
    tbl_pr = table._tbl.tblPr

    tbl_w = tbl_pr.find(qn("w:tblW"))
    if tbl_w is None:
        tbl_w = OxmlElement("w:tblW")
        tbl_pr.append(tbl_w)
    tbl_w.set(qn("w:w"), str(sum(widths_dxa)))
    tbl_w.set(qn("w:type"), "dxa")

    tbl_ind = tbl_pr.find(qn("w:tblInd"))
    if tbl_ind is None:
        tbl_ind = OxmlElement("w:tblInd")
        tbl_pr.append(tbl_ind)
    tbl_ind.set(qn("w:w"), str(indent_dxa))
    tbl_ind.set(qn("w:type"), "dxa")

    layout = tbl_pr.find(qn("w:tblLayout"))
    if layout is None:
        layout = OxmlElement("w:tblLayout")
        tbl_pr.append(layout)
    layout.set(qn("w:type"), "fixed")

    old_grid = table._tbl.tblGrid
    new_grid = OxmlElement("w:tblGrid")
    for width in widths_dxa:
        grid_col = OxmlElement("w:gridCol")
        grid_col.set(qn("w:w"), str(width))
        new_grid.append(grid_col)
    table._tbl.replace(old_grid, new_grid)

    for row in table.rows:
        set_cant_split_row(row)
        for idx, cell in enumerate(row.cells):
            width = widths_dxa[min(idx, len(widths_dxa) - 1)]
            tc_pr = cell._tc.get_or_add_tcPr()
            tc_w = tc_pr.find(qn("w:tcW"))
            if tc_w is None:
                tc_w = OxmlElement("w:tcW")
                tc_pr.append(tc_w)
            tc_w.set(qn("w:w"), str(width))
            tc_w.set(qn("w:type"), "dxa")
            cell.width = Inches(width / 1440)
            cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.CENTER
            set_cell_margins(cell)


def set_run_font(run, size=None, color=None, bold=None, italic=None, name="Calibri") -> None:
    run.font.name = name
    run._element.get_or_add_rPr().rFonts.set(qn("w:ascii"), name)
    run._element.get_or_add_rPr().rFonts.set(qn("w:hAnsi"), name)
    if size is not None:
        run.font.size = Pt(size)
    if color:
        run.font.color.rgb = RGBColor.from_string(color)
    if bold is not None:
        run.bold = bold
    if italic is not None:
        run.italic = italic


def add_page_field(paragraph, field_name: str) -> None:
    run = paragraph.add_run()
    fld_char_begin = OxmlElement("w:fldChar")
    fld_char_begin.set(qn("w:fldCharType"), "begin")
    instr_text = OxmlElement("w:instrText")
    instr_text.set(qn("xml:space"), "preserve")
    instr_text.text = field_name
    fld_char_end = OxmlElement("w:fldChar")
    fld_char_end.set(qn("w:fldCharType"), "end")
    run._r.extend([fld_char_begin, instr_text, fld_char_end])
    set_run_font(run, size=9, color=MUTED)


def configure_styles(doc: Document) -> None:
    normal = doc.styles["Normal"]
    normal.font.name = "Calibri"
    normal._element.rPr.rFonts.set(qn("w:ascii"), "Calibri")
    normal._element.rPr.rFonts.set(qn("w:hAnsi"), "Calibri")
    normal.font.size = Pt(11)
    normal.font.color.rgb = RGBColor.from_string(INK)
    normal.paragraph_format.space_before = Pt(0)
    normal.paragraph_format.space_after = Pt(6)
    normal.paragraph_format.line_spacing = 1.25

    for style_name, size, color, before, after in (
        ("Heading 1", 16, BLUE, 18, 10),
        ("Heading 2", 13, BLUE, 14, 7),
        ("Heading 3", 12, DARK_BLUE, 10, 5),
    ):
        style = doc.styles[style_name]
        style.font.name = "Calibri"
        style._element.rPr.rFonts.set(qn("w:ascii"), "Calibri")
        style._element.rPr.rFonts.set(qn("w:hAnsi"), "Calibri")
        style.font.size = Pt(size)
        style.font.bold = True
        style.font.color.rgb = RGBColor.from_string(color)
        style.paragraph_format.space_before = Pt(before)
        style.paragraph_format.space_after = Pt(after)
        style.paragraph_format.keep_with_next = True

    for style_name in ("List Bullet", "List Number"):
        style = doc.styles[style_name]
        style.font.name = "Calibri"
        style._element.rPr.rFonts.set(qn("w:ascii"), "Calibri")
        style._element.rPr.rFonts.set(qn("w:hAnsi"), "Calibri")
        style.font.size = Pt(11)
        style.paragraph_format.left_indent = Inches(0.375)
        style.paragraph_format.first_line_indent = Inches(-0.188)
        style.paragraph_format.space_after = Pt(4)
        style.paragraph_format.line_spacing = 1.25


def configure_page(doc: Document) -> None:
    # Define both variants explicitly.  Word may keep the host application's
    # odd/even layout preference while exporting, so relying only on the
    # default header can make even pages lose their header and footer.
    doc.settings.odd_and_even_pages_header_footer = True
    for section in doc.sections:
        section.different_first_page_header_footer = False
        section.page_width = Inches(8.5)
        section.page_height = Inches(11)
        section.top_margin = Inches(1)
        section.right_margin = Inches(1)
        section.bottom_margin = Inches(0.8)
        section.left_margin = Inches(1)
        section.header_distance = Inches(0.492)
        section.footer_distance = Inches(0.492)

        for header in (section.header, section.even_page_header):
            p = header.paragraphs[0]
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            p.paragraph_format.space_after = Pt(0)
            r = p.add_run("GABIRUSYSTEM  |  PLANO DE EVOLUÇÃO")
            set_run_font(r, size=8.5, color=MUTED, bold=True)

            p_pr = p._p.get_or_add_pPr()
            p_bdr = OxmlElement("w:pBdr")
            bottom = OxmlElement("w:bottom")
            bottom.set(qn("w:val"), "single")
            bottom.set(qn("w:sz"), "6")
            bottom.set(qn("w:space"), "6")
            bottom.set(qn("w:color"), LIGHT_BLUE)
            p_bdr.append(bottom)
            p_pr.append(p_bdr)

        for footer in (section.footer, section.even_page_footer):
            fp = footer.paragraphs[0]
            fp.alignment = WD_ALIGN_PARAGRAPH.RIGHT
            fp.paragraph_format.space_before = Pt(0)
            fr = fp.add_run("Página ")
            set_run_font(fr, size=9, color=MUTED)
            add_page_field(fp, "PAGE")
            fr = fp.add_run(" de ")
            set_run_font(fr, size=9, color=MUTED)
            add_page_field(fp, "NUMPAGES")


def add_title_block(doc: Document) -> None:
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_before = Pt(24)
    p.paragraph_format.space_after = Pt(16)
    if LOGO.exists():
        r = p.add_run()
        picture = r.add_picture(str(LOGO), width=Inches(1.55))
        picture._inline.docPr.set("title", "Logotipo GabiruSystem")
        picture._inline.docPr.set(
            "descr",
            "Logotipo do GabiruSystem com um dragão azul e elementos de impressão 3D.",
        )

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_after = Pt(7)
    r = p.add_run("PLANO DE EVOLUÇÃO")
    set_run_font(r, size=12, color=GOLD, bold=True)

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_after = Pt(8)
    r = p.add_run("GabiruSystem")
    set_run_font(r, size=30, color=NAVY, bold=True)

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_after = Pt(26)
    r = p.add_run("Cronograma de simplificação, evolução operacional e diferenciais")
    set_run_font(r, size=14, color=DARK_BLUE)

    table = doc.add_table(rows=3, cols=2)
    table.style = "Table Grid"
    set_table_geometry(table, [2700, 6660])
    metadata = [
        ("Finalidade", "Guia executável para implementação posterior pelo Codex"),
        ("Horizonte estimado", "27 a 42 semanas, organizado em 30 sprints de até 2 semanas"),
        ("Atualizado em", date.today().strftime("%d/%m/%Y")),
    ]
    for i, (label, value) in enumerate(metadata):
        set_cell_shading(table.cell(i, 0), LIGHT_BLUE)
        p1 = table.cell(i, 0).paragraphs[0]
        p1.paragraph_format.space_after = Pt(0)
        r1 = p1.add_run(label)
        set_run_font(r1, size=10, color=NAVY, bold=True)
        p2 = table.cell(i, 1).paragraphs[0]
        p2.paragraph_format.space_after = Pt(0)
        r2 = p2.add_run(value)
        set_run_font(r2, size=10, color=INK)

    doc.add_paragraph()
    add_callout(
        doc,
        "Decisão central",
        "O primeiro investimento deve ser a unificação do fluxo Pedido → Orçamento → Ordem de Produção → Produção → Venda → Financeiro. Recursos avançados devem entrar somente depois que esse fluxo estiver integrado e rastreável.",
        fill="FFF8E6",
        accent=GOLD,
    )
    p = doc.add_paragraph()
    p.paragraph_format.space_before = Pt(16)
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    r = p.add_run("Documento preparado para ser anexado diretamente a uma nova tarefa do Codex.")
    set_run_font(r, size=9.5, color=MUTED, italic=True)
    doc.add_page_break()


def add_callout(doc: Document, label: str, text: str, fill=CALLOUT, accent=BLUE) -> None:
    table = doc.add_table(rows=1, cols=1)
    set_table_geometry(table, [9360])
    set_cell_shading(table.cell(0, 0), fill)
    cell = table.cell(0, 0)
    set_cell_margins(cell, top=150, start=180, bottom=150, end=180)
    p = cell.paragraphs[0]
    p.paragraph_format.space_after = Pt(2)
    r = p.add_run(label.upper())
    set_run_font(r, size=9, color=accent, bold=True)
    p = cell.add_paragraph()
    p.paragraph_format.space_after = Pt(0)
    r = p.add_run(text)
    set_run_font(r, size=10.5, color=INK)
    after = doc.add_paragraph()
    after.paragraph_format.space_after = Pt(2)


def add_bullets(doc: Document, items: list[str]) -> None:
    numbering = doc.part.numbering_part.element
    style_num_id = int(doc.styles["List Bullet"]._element.pPr.numPr.numId.val)
    style_num = next(
        element for element in numbering.findall(qn("w:num"))
        if int(element.get(qn("w:numId"))) == style_num_id
    )
    abstract_id = int(style_num.find(qn("w:abstractNumId")).get(qn("w:val")))
    next_num_id = max(
        [int(element.get(qn("w:numId"))) for element in numbering.findall(qn("w:num"))],
        default=0,
    ) + 1

    for index, item in enumerate(items):
        num_id = next_num_id + index
        num = OxmlElement("w:num")
        num.set(qn("w:numId"), str(num_id))
        abstract_ref = OxmlElement("w:abstractNumId")
        abstract_ref.set(qn("w:val"), str(abstract_id))
        num.append(abstract_ref)
        numbering.append(num)

        p = doc.add_paragraph()
        p.paragraph_format.left_indent = Inches(0.375)
        p.paragraph_format.first_line_indent = Inches(-0.188)
        p.paragraph_format.space_before = Pt(4 if index == 0 else 0)
        p.paragraph_format.space_after = Pt(4)
        p.paragraph_format.line_spacing = 1.25
        p.paragraph_format.keep_together = True
        p_pr = p._p.get_or_add_pPr()
        num_pr = OxmlElement("w:numPr")
        ilvl = OxmlElement("w:ilvl")
        ilvl.set(qn("w:val"), "0")
        num_id_el = OxmlElement("w:numId")
        num_id_el.set(qn("w:val"), str(num_id))
        num_pr.extend([ilvl, num_id_el])
        p_pr.insert(0, num_pr)
        p.add_run(item)


def add_numbered(doc: Document, items: list[str]) -> None:
    numbering = doc.part.numbering_part.element
    abstract_ids = [int(el.get(qn("w:abstractNumId"))) for el in numbering.findall(qn("w:abstractNum"))]
    num_ids = [int(el.get(qn("w:numId"))) for el in numbering.findall(qn("w:num"))]
    abstract_id = max(abstract_ids, default=0) + 1
    num_id = max(num_ids, default=0) + 1

    abstract = OxmlElement("w:abstractNum")
    abstract.set(qn("w:abstractNumId"), str(abstract_id))
    multi = OxmlElement("w:multiLevelType")
    multi.set(qn("w:val"), "singleLevel")
    abstract.append(multi)
    lvl = OxmlElement("w:lvl")
    lvl.set(qn("w:ilvl"), "0")
    start = OxmlElement("w:start")
    start.set(qn("w:val"), "1")
    num_fmt = OxmlElement("w:numFmt")
    num_fmt.set(qn("w:val"), "decimal")
    lvl_text = OxmlElement("w:lvlText")
    lvl_text.set(qn("w:val"), "%1.")
    lvl_jc = OxmlElement("w:lvlJc")
    lvl_jc.set(qn("w:val"), "left")
    p_pr = OxmlElement("w:pPr")
    tabs = OxmlElement("w:tabs")
    tab = OxmlElement("w:tab")
    tab.set(qn("w:val"), "num")
    tab.set(qn("w:pos"), "540")
    tabs.append(tab)
    ind = OxmlElement("w:ind")
    ind.set(qn("w:left"), "540")
    ind.set(qn("w:hanging"), "270")
    spacing = OxmlElement("w:spacing")
    spacing.set(qn("w:after"), "80")
    spacing.set(qn("w:line"), "300")
    spacing.set(qn("w:lineRule"), "auto")
    p_pr.extend([tabs, ind, spacing])
    lvl.extend([start, num_fmt, lvl_text, lvl_jc, p_pr])
    abstract.append(lvl)
    first_num = numbering.find(qn("w:num"))
    numbering.insert(numbering.index(first_num) if first_num is not None else len(numbering), abstract)

    num = OxmlElement("w:num")
    num.set(qn("w:numId"), str(num_id))
    abstract_ref = OxmlElement("w:abstractNumId")
    abstract_ref.set(qn("w:val"), str(abstract_id))
    num.append(abstract_ref)
    numbering.append(num)

    for item in items:
        p = doc.add_paragraph()
        p.paragraph_format.left_indent = Inches(0.375)
        p.paragraph_format.first_line_indent = Inches(-0.188)
        p.paragraph_format.space_after = Pt(4)
        p.paragraph_format.line_spacing = 1.25
        p.paragraph_format.keep_together = True
        p_pr = p._p.get_or_add_pPr()
        num_pr = OxmlElement("w:numPr")
        ilvl = OxmlElement("w:ilvl")
        ilvl.set(qn("w:val"), "0")
        num_id_el = OxmlElement("w:numId")
        num_id_el.set(qn("w:val"), str(num_id))
        num_pr.extend([ilvl, num_id_el])
        p_pr.insert(0, num_pr)
        p.add_run(item)


def add_heading(doc: Document, text: str, level: int = 1):
    p = doc.add_heading(text, level=level)
    p.paragraph_format.keep_with_next = True
    return p


def add_table(doc: Document, headers: list[str], rows: list[list[str]], widths: list[int], font_size=9.2) -> None:
    table = doc.add_table(rows=1, cols=len(headers))
    table.style = "Table Grid"
    set_table_geometry(table, widths)
    set_repeat_table_header(table.rows[0])
    for j, header in enumerate(headers):
        cell = table.cell(0, j)
        set_cell_shading(cell, LIGHT_BLUE)
        p = cell.paragraphs[0]
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.keep_with_next = True
        r = p.add_run(header)
        set_run_font(r, size=9.2, color=NAVY, bold=True)
    for i, values in enumerate(rows, 1):
        cells = table.add_row().cells
        for j, value in enumerate(values):
            p = cells[j].paragraphs[0]
            p.paragraph_format.space_after = Pt(0)
            p.alignment = WD_ALIGN_PARAGRAPH.CENTER if j in (0, len(values) - 1) else WD_ALIGN_PARAGRAPH.LEFT
            r = p.add_run(value)
            set_run_font(r, size=font_size, color=INK)
            if i % 2 == 0:
                set_cell_shading(cells[j], "FAFBFC")
        set_table_geometry(table, widths)
    doc.add_paragraph().paragraph_format.space_after = Pt(2)


def add_sprint(doc: Document, number: str, title: str, complexity: str, effort: str, objective: str,
               deliveries: list[str], acceptance: list[str], dependencies: str = "Nenhuma adicional") -> None:
    add_heading(doc, f"Sprint {number} — {title}", 2)
    p = doc.add_paragraph()
    p.paragraph_format.space_after = Pt(4)
    for label, value in (("Complexidade", complexity), ("Esforço", effort), ("Dependências", dependencies)):
        r = p.add_run(f"{label}: ")
        set_run_font(r, size=9.5, color=NAVY, bold=True)
        r = p.add_run(value + ("  |  " if label != "Dependências" else ""))
        set_run_font(r, size=9.5, color=MUTED)
    p = doc.add_paragraph(objective)
    p.paragraph_format.space_after = Pt(4)
    r = p.runs[0]
    set_run_font(r, size=10.5, color=INK)
    p = doc.add_paragraph()
    p.paragraph_format.space_after = Pt(4)
    p.paragraph_format.keep_with_next = True
    r = p.add_run("Entregas")
    set_run_font(r, size=10, color=DARK_BLUE, bold=True)
    add_bullets(doc, deliveries)
    p = doc.add_paragraph()
    p.paragraph_format.space_after = Pt(4)
    p.paragraph_format.keep_with_next = True
    if number == "1":
        p.paragraph_format.page_break_before = True
    r = p.add_run("Critérios de aceite")
    set_run_font(r, size=10, color=GREEN, bold=True)
    add_bullets(doc, acceptance)


def build_document() -> None:
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    doc = Document()
    configure_styles(doc)
    configure_page(doc)
    add_title_block(doc)

    add_heading(doc, "1. Como usar este documento", 1)
    doc.add_paragraph(
        "Este plano funciona como fonte de verdade para a evolução do GabiruSystem. Ao ser enviado ao Codex, a implementação deve ocorrer uma fase por vez, respeitando as dependências e os critérios de aceite. O cronograma considera desenvolvimento, migração de dados, testes e publicação."
    )
    add_numbered(doc, [
        "Começar pela Fase 1 e concluir o portão de qualidade antes de abrir a Fase 2.",
        "Executar um sprint por vez, registrando o que foi concluído, os testes executados e as pendências.",
        "Preservar dados, autenticação, isolamento entre empresas e compatibilidade com registros antigos.",
        "Publicar somente versões aprovadas nos destinos atuais: API Azure, web GitHub Pages e APK Android versionado.",
        "Não antecipar diferenciais da Fase 3 enquanto o fluxo operacional principal estiver fragmentado.",
    ])

    add_heading(doc, "2. Contexto técnico atual", 1)
    add_table(doc, ["Camada", "Tecnologia / destino", "Diretriz"], [
        ["Aplicativo", "Flutter/Dart — Android e Web", "Manter interface responsiva, modo claro/escuro e comportamento consistente."],
        ["API", ".NET Minimal API", "Manter contratos compatíveis e validar todas as regras críticas no servidor."],
        ["Banco", "MongoDB", "Toda entidade de negócio deve permanecer isolada por empresa/tenant."],
        ["Hospedagem da API", "Azure App Service", "Monitorar disponibilidade, métricas e custos sem expor credenciais."],
        ["Hospedagem web", "GitHub Pages", "Gerar build de produção com base URL correta e favicon/ícones atualizados."],
        ["Aplicativo Android", "APK release versionado", "Nomear sempre GabiruSystem-vX.Y.Z.apk e manter atualização interna compatível."],
        ["Legado", "Base44", "Usar apenas como referência funcional/visual; não reintroduzir dependência no produto atual."],
    ], [1700, 2860, 4800], font_size=9)

    heading = add_heading(doc, "3. Problema principal e arquitetura-alvo", 1)
    heading.paragraph_format.page_break_before = True
    add_callout(
        doc,
        "Problema principal",
        "Os módulos centrais ainda podem representar o mesmo trabalho em registros separados. Isso gera retrabalho, divergência de status, estoque sem reserva confiável e dificuldade para comparar custo previsto com custo real.",
        fill="FDECEC",
        accent=RED,
    )
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_before = Pt(10)
    p.paragraph_format.space_after = Pt(12)
    r = p.add_run("PEDIDO  →  ORÇAMENTO  →  ORDEM DE PRODUÇÃO  →  PRODUÇÃO  →  VENDA  →  FINANCEIRO")
    set_run_font(r, size=12, color=NAVY, bold=True)
    doc.add_paragraph(
        "A arquitetura-alvo deve tratar esse encadeamento como um único fluxo de negócio. Cada registro relacionado deve carregar empresaId e workflowId, com histórico de transições, usuário responsável, data/hora e origem da alteração."
    )
    add_bullets(doc, [
        "Uma ação confirmada cria ou atualiza automaticamente a próxima etapa, sem digitação duplicada.",
        "O status principal do fluxo é calculado a partir das etapas e não mantido manualmente em telas diferentes.",
        "Materiais, custos, prazos, pagamentos e rastreabilidade permanecem ligados ao mesmo workflowId.",
        "Migrações devem ser idempotentes, auditáveis e testadas com cópia de segurança antes de produção.",
    ])

    add_heading(doc, "4. Escala de complexidade e estimativas", 1)
    add_table(doc, ["Nível", "Esforço estimado", "Uso no cronograma"], [
        ["Baixa", "Até 2 dias úteis", "Ajustes de navegação, visibilidade, filtros e apresentação."],
        ["Média", "3 a 5 dias úteis", "Unificações locais, regras de negócio e telas com API existente."],
        ["Alta", "6 a 10 dias úteis", "Novos modelos, migrações, automações e múltiplas telas."],
        ["Muito alta", "Mais de 10 dias úteis", "Planejamento, integrações externas ou análise automática de arquivos."],
    ], [1600, 2200, 5560])
    add_callout(
        doc,
        "Premissa de planejamento",
        "Um sprint corresponde a até duas semanas. As estimativas incluem implementação, testes, correções, atualização de versão e preparação de publicação. O total previsto é de 27 a 42 semanas.",
    )

    add_heading(doc, "5. Visão geral do cronograma", 1)
    add_table(doc, ["Fase", "Objetivo", "Sprints", "Duração"], [
        ["1 — Simplificar e unificar", "Reduzir duplicidade e criar um fluxo operacional único.", "1 a 6", "5–7 semanas"],
        ["2 — Operação prioritária", "Controlar produção, custos reais, qualidade, cliente e pagamento.", "7 a 18", "10–15 semanas"],
        ["3 — Diferenciais", "Adicionar automação, rastreabilidade avançada e integrações.", "19 a 30", "12–20 semanas"],
    ], [1800, 4200, 1400, 1960])
    doc.add_paragraph(
        "As durações podem se sobrepor apenas quando os trabalhos não compartilham o mesmo modelo de dados. A migração do fluxo central nunca deve ser executada em paralelo com mudanças destrutivas nos mesmos registros."
    )

    add_heading(doc, "6. Fase 1 — Simplificação e unificação", 1)
    doc.add_paragraph(
        "Objetivo: diminuir a complexidade visual, eliminar módulos duplicados e estabelecer o fluxo único que sustentará todas as demais evoluções. Esta é a fase obrigatória."
    )
    add_sprint(doc, "1", "Navegação, visibilidade e permissões", "Baixa a média", "3–5 dias",
        "Limpar o menu e exibir cada função somente para quem realmente precisa dela.",
        [
            "Mover Categorias para dentro de Produtos e Insumos.",
            "Mover Auditoria para Configurações.",
            "Exibir consumo Azure somente ao dono do SaaS.",
            "Tornar Vendedores um módulo opcional por empresa.",
            "Criar permissões/feature flags por papel e empresa.",
        ],
        [
            "Nenhum link ou botão leva a uma página inexistente.",
            "Contraste é legível em modo claro e escuro.",
            "Usuário comum nunca visualiza controles exclusivos do dono do SaaS.",
        ])
    add_sprint(doc, "2", "Painéis e marketplace sem duplicidade", "Média", "3–5 dias",
        "Consolidar telas que exibem ou editam as mesmas informações.",
        [
            "Unificar Painel SaaS e Dashboard SaaS em uma única área administrativa.",
            "Unificar Calculadora de Marketplace e Taxas de Marketplace.",
            "Manter tarifas editáveis, histórico e fonte dos valores.",
        ],
        [
            "Existe um único caminho para cada função.",
            "Cálculos de taxa/comissão possuem testes com valores fixos e percentuais.",
            "Rotas antigas redirecionam para a nova tela durante a transição.",
        ], "Sprint 1")
    add_sprint(doc, "3", "Equipamentos, impressoras e manutenção", "Média", "3–5 dias",
        "Transformar cadastros relacionados em uma única visão de equipamentos.",
        [
            "Usar Equipamentos como cadastro principal.",
            "Representar impressoras como tipo de equipamento.",
            "Exibir manutenção como aba/histórico do equipamento.",
            "Preservar energia, depreciação, custo operacional e perfis de impressão.",
        ],
        [
            "Nenhum equipamento é duplicado pela migração.",
            "Produtos antigos continuam vinculados ao equipamento correto.",
            "Histórico de manutenção permanece consultável.",
        ], "Sprint 1")
    add_sprint(doc, "4", "Estoque unificado", "Alta", "6–10 dias",
        "Criar uma única visão de movimentações para materiais, produtos e kits.",
        [
            "Padronizar entradas, saídas, ajustes, reservas e liberações.",
            "Manter unidade base e conversões corretas, especialmente kg para g.",
            "Ordenar listagens e movimentações pelo registro mais recente.",
            "Exibir saldo disponível, reservado e total.",
        ],
        [
            "Saldo nunca fica divergente após venda, cancelamento ou exclusão.",
            "Conversões de unidade possuem testes automatizados.",
            "Migração mantém o saldo histórico por empresa.",
        ], "Sprints 1 e 3")
    add_sprint(doc, "5", "Modelo do fluxo único e migração", "Muito alta", "10–15 dias",
        "Introduzir workflowId e relacionar pedido, orçamento, produção, venda e financeiro.",
        [
            "Criar modelo raiz do fluxo com empresaId, clienteId, origem, status e histórico.",
            "Relacionar registros existentes ao workflowId sem perda de dados.",
            "Definir máquina de estados e transições permitidas.",
            "Criar migração idempotente com relatório de inconsistências.",
        ],
        [
            "Migração pode ser executada novamente sem duplicar registros.",
            "Todo fluxo pertence a exatamente uma empresa.",
            "Registros incompletos são sinalizados, não apagados.",
            "Existe teste ponta a ponta com dados migrados.",
        ], "Sprints 2, 3 e 4")
    add_sprint(doc, "6", "Automação do fluxo ponta a ponta", "Alta", "8–10 dias",
        "Eliminar recadastro manual entre as etapas do negócio.",
        [
            "Converter orçamento aprovado em pedido/ordem de produção.",
            "Converter produção concluída em venda e lançamento financeiro conforme regra definida.",
            "Sincronizar status e registrar autor/data de cada transição.",
            "Exibir linha do tempo única ao abrir detalhes.",
        ],
        [
            "O fluxo completo funciona sem digitar novamente cliente, itens, preços ou prazos.",
            "Cancelar ou reabrir uma etapa aplica regras consistentes nas etapas seguintes.",
            "Detalhes e Editar executam ações distintas em todas as telas.",
        ], "Sprint 5")

    gate_heading = add_heading(doc, "Portão de qualidade da Fase 1", 2)
    add_bullets(doc, [
        "Fluxo ponta a ponta validado com empresa de teste e dados reais representativos.",
        "Nenhum vazamento de dados entre empresas; donoDoSaaS permanece protegido no servidor.",
        "Testes de API, Flutter e migração aprovados.",
        "Web e Android funcionam em telas pequenas sem overflow.",
        "Só após este portão a Fase 2 pode começar.",
    ])

    add_heading(doc, "7. Fase 2 — Funcionalidades prioritárias", 1)
    doc.add_paragraph(
        "Objetivo: transformar o fluxo unificado em uma operação diária confiável, com planejamento, custo real, qualidade, cliente e recebimento."
    )
    phase2 = [
        ("7", "Reserva automática de materiais", "Alta", "6–8 dias", "Reservar materiais ao aprovar produção e liberar/consumir conforme status.", "Fase 1"),
        ("8", "Custo previsto versus custo real", "Alta", "6–10 dias", "Registrar snapshots de preço, consumo, energia, máquina e mão de obra.", "Sprint 7"),
        ("9", "Falhas, perdas e reimpressões", "Média", "3–5 dias", "Registrar causa, material perdido, tempo, custo e vínculo com reimpressão.", "Sprint 8"),
        ("10", "Qualidade e rastreabilidade", "Alta", "6–10 dias", "Checklist de qualidade, lote, responsável, arquivos e histórico por item.", "Sprint 9"),
        ("11–12", "Cronograma Gantt de produção", "Muito alta", "10–15 dias", "Planejar ordens por equipamento, duração, prioridade e prazo.", "Sprints 7–10"),
        ("13–14", "Fila inteligente de produção", "Muito alta", "10–15 dias", "Sugerir sequência por prazo, disponibilidade, material e compatibilidade.", "Sprints 11–12"),
        ("15", "Aprovação de orçamento por link", "Alta", "6–8 dias", "Permitir visualizar, aprovar ou rejeitar com registro de data e identidade.", "Sprint 6"),
        ("16–17", "Portal do cliente", "Muito alta", "10–15 dias", "Acompanhar orçamento, pedido, produção, arquivos, pagamentos e mensagens.", "Sprint 15"),
        ("18", "Pagamento e entrega", "Alta", "6–10 dias", "Integrar Pix e cálculo/rastreamento de frete sem acoplar o núcleo a um fornecedor.", "Sprints 15–17"),
    ]
    add_table(doc, ["Sprint", "Entrega", "Complexidade", "Esforço", "Dependência"],
        [[a, b, c, d, f] for a, b, c, d, _, f in phase2], [950, 3550, 1500, 1500, 1860], font_size=8.5)
    for number, title, complexity, effort, objective, dependency in phase2:
        add_heading(doc, f"Sprint {number} — {title}", 2)
        p = doc.add_paragraph()
        p.paragraph_format.keep_with_next = True
        r = p.add_run("Objetivo: ")
        set_run_font(r, size=10, color=NAVY, bold=True)
        p.add_run(objective)
        p = doc.add_paragraph()
        p.paragraph_format.space_after = Pt(5)
        p.paragraph_format.keep_with_next = True
        r = p.add_run("Dependência: ")
        set_run_font(r, size=9.5, color=NAVY, bold=True)
        p.add_run(dependency)
        add_bullets(doc, [
            "Regra de negócio validada também na API, sem depender apenas da interface.",
            "Histórico e auditoria preservados por empresa e workflowId.",
            "Testes automatizados cobrem sucesso, cancelamento, repetição e dados incompletos.",
        ])

    add_heading(doc, "Portão de qualidade da Fase 2", 2)
    add_bullets(doc, [
        "Planejamento mostra capacidade real e não permite sobreposição invisível de equipamento.",
        "Custo real explica desvios de material, tempo, energia, mão de obra e falhas.",
        "Cliente consegue aprovar e acompanhar sem receber acesso administrativo.",
        "Pagamentos e entregas são resilientes a indisponibilidade do fornecedor externo.",
    ])

    add_heading(doc, "8. Fase 3 — Diferenciais competitivos", 1)
    doc.add_paragraph(
        "Objetivo: adicionar recursos que diferenciem o GabiruSystem sem transformar o produto em um slicer, controlador universal de impressoras ou sistema contábil completo."
    )
    phase3 = [
        ["19", "Perfis de impressão e QR Code", "Média", "3–5 dias", "Fase 2"],
        ["20", "Biblioteca de arquivos", "Alta", "6–10 dias", "Sprint 10"],
        ["21", "Upload e visualizador 3D", "Alta", "6–10 dias", "Sprint 20"],
        ["22", "Manutenção inteligente", "Alta", "6–10 dias", "Sprints 3 e 13–14"],
        ["23", "Analytics operacional", "Alta", "6–10 dias", "Dados reais da Fase 2"],
        ["24", "Webhooks e n8n", "Alta", "6–10 dias", "Fluxo estável"],
        ["25–26", "Análise automática de arquivos", "Muito alta", "10–20 dias", "Sprint 21"],
        ["27", "Identificação por NFC", "Média", "3–5 dias", "Sprint 19"],
        ["28–30", "Integrações externas", "Muito alta", "15–30 dias", "Sprints 18 e 24"],
    ]
    add_table(doc, ["Sprint", "Entrega", "Complexidade", "Esforço", "Dependência"], phase3,
        [950, 3500, 1550, 1500, 1860], font_size=8.5)

    add_heading(doc, "Critérios específicos da Fase 3", 2)
    add_bullets(doc, [
        "Arquivos têm política de tamanho, tipo, antivírus, retenção e exclusão vinculada ao registro proprietário.",
        "Visualização 3D não altera o arquivo original e funciona com fallback em dispositivos limitados.",
        "Webhooks são assinados, repetíveis e registrados; falhas usam reprocessamento com limite.",
        "Análises automáticas mostram nível de confiança e permitem correção manual.",
        "Integrações externas usam adaptadores, evitando dependência rígida de um fornecedor.",
    ])

    add_heading(doc, "9. O que juntar, esconder ou adiar", 1)
    add_table(doc, ["Decisão", "Itens", "Tratamento recomendado"], [
        ["Juntar", "Painel SaaS + Dashboard SaaS", "Uma única área do dono do SaaS, com abas de empresas, consumo, cobrança e auditoria."],
        ["Juntar", "Calculadora + Taxas de Marketplace", "Cadastro de tarifas e simulação na mesma tela, com fonte e data de atualização."],
        ["Juntar", "Equipamentos + Impressoras + Manutenção", "Equipamento como raiz; tipo, custos, perfis e manutenção em abas."],
        ["Juntar", "Estoques separados", "Livro único de movimentações com saldos total, reservado e disponível."],
        ["Esconder", "Categorias no menu", "Acessar dentro de Produtos e Insumos."],
        ["Esconder", "Auditoria", "Disponível em Configurações para papéis autorizados."],
        ["Esconder", "Uso Azure", "Exclusivo do dono do SaaS."],
        ["Opcional", "Vendedores", "Ativado por empresa, sem ocupar o menu de quem não usa."],
        ["Adiar", "Slicer próprio e controle universal", "Usar integrações; escopo e suporte seriam desproporcionais ao valor imediato."],
        ["Adiar", "IA de detecção de falhas", "Só considerar após coleta suficiente de dados reais e estabilidade da produção."],
        ["Adiar", "Contabilidade/fiscal completo", "Exportar e integrar com soluções especializadas."],
        ["Remover do foco", "Marketplace social próprio", "Priorizar operação de impressão 3D e canais de venda já existentes."],
    ], [1500, 3000, 4860], font_size=8.7)

    add_heading(doc, "10. Requisitos técnicos transversais", 1)
    add_heading(doc, "10.1 Dados e segurança", 2)
    add_bullets(doc, [
        "empresaId obrigatório em toda entidade de negócio e filtro aplicado no servidor.",
        "donoDoSaaS alterável somente por mecanismo administrativo seguro; nunca por payload comum do cliente.",
        "Exclusão de empresa remove usuários, dados, arquivos e vínculos, permitindo reutilização de e-mail conforme política definida.",
        "Exclusões de produtos, kits e outros registros removem arquivos órfãos do servidor de modo rastreável.",
        "Segredos permanecem em variáveis seguras do Azure e nunca entram no repositório ou no aplicativo compilado.",
    ])
    add_heading(doc, "10.2 Compatibilidade e experiência", 2)
    add_bullets(doc, [
        "Web e Android compartilham regras e nomenclaturas, respeitando diferenças de interação.",
        "Campos aceitam Tab, copiar/colar e atalhos de teclado no ambiente web/desktop.",
        "Modais e botões flutuantes não causam overflow e mantêm espaçamento adequado em telas pequenas.",
        "Listagens exibem por padrão o registro mais recente, com filtros e ordenação explícitos.",
        "Modo escuro mantém contraste suficiente em textos, ícones, campos, gráficos e painel SaaS.",
    ])
    add_heading(doc, "10.3 Offline e sincronização", 2)
    add_bullets(doc, [
        "Fila de sincronização mostra ao usuário todas as alterações pendentes ao tocar no ícone.",
        "Cada operação possui identificador idempotente para evitar cadastros duplicados.",
        "Conflitos exibem opção segura de resolução; falhas não apagam dados locais.",
        "A ordem de sincronização respeita dependências: cadastros-base antes de itens relacionados.",
    ])

    add_heading(doc, "11. Definição de pronto para cada sprint", 1)
    add_table(doc, ["Área", "Critério obrigatório"], [
        ["Código", "Mudanças focadas, legíveis, sem segredos e sem apagar alterações do usuário."],
        ["API", "Build aprovado, validações no servidor, autorização por empresa e compatibilidade de contrato."],
        ["Flutter", "Análise estática e testes aprovados; layout verificado em web e Android."],
        ["Dados", "Migração idempotente, rollback/recuperação documentado e amostra de produção validada."],
        ["Arquivos", "Upload, acesso, substituição e exclusão testados; nenhum arquivo órfão conhecido."],
        ["Acessibilidade", "Contraste, foco, teclado, rótulos e estados de carregamento/erro verificados."],
        ["Publicação", "Versão incrementada, web/API verificadas e APK nomeado com a versão."],
        ["Registro", "Resumo do sprint, testes executados, riscos e itens adiados documentados."],
    ], [1900, 7460])

    add_heading(doc, "12. Estratégia de versões e entregas", 1)
    add_table(doc, ["Marco", "Conteúdo sugerido", "Condição para liberar"], [
        ["Versão A", "Sprints 1–4: navegação e cadastros unificados", "Migração visual e de estoque aprovada."],
        ["Versão B", "Sprints 5–6: fluxo único", "Teste ponta a ponta e migração aprovados."],
        ["Versão C", "Sprints 7–10: materiais, custos, falhas e qualidade", "Custos previstos/reais conciliados."],
        ["Versão D", "Sprints 11–18: planejamento e cliente", "Gantt, fila, aprovação, portal e pagamento estáveis."],
        ["Versão E", "Sprints 19–24: arquivos, QR, analytics e webhooks", "Segurança e reprocessamento validados."],
        ["Versão F", "Sprints 25–30: automação e integrações", "Métricas de confiança, custo e suporte aprovadas."],
    ], [1550, 4850, 2960], font_size=8.8)

    add_heading(doc, "13. Checklist de início para o Codex", 1)
    add_numbered(doc, [
        "Ler README.md e as instruções AGENTS.md do repositório.",
        "Inspecionar o estado atual do código e preservar mudanças existentes não relacionadas.",
        "Mapear entidades, endpoints, telas e serviços afetados pelo sprint escolhido.",
        "Confirmar o modelo de dados e as regras de migração antes de alterar registros persistidos.",
        "Implementar API e Flutter de forma compatível, com testes proporcionais ao risco.",
        "Executar builds e testes; corrigir regressões antes de avançar.",
        "Gerar um resumo objetivo do que mudou e do que ainda depende de sprint futuro.",
        "Quando houver ordem explícita de publicação, publicar API, web e APK e verificar os três destinos.",
    ])

    add_heading(doc, "14. Prompt pronto para enviar ao Codex", 1)
    add_callout(
        doc,
        "Instrução reutilizável",
        "Use este documento como fonte de verdade para evoluir o GabiruSystem. Comece pela primeira fase ou sprint ainda não concluído. Antes de alterar o código, inspecione o repositório, identifique dependências e preserve dados e mudanças existentes. Implemente apenas o escopo do sprint atual, incluindo API .NET, MongoDB e Flutter quando aplicável. Garanta isolamento por empresa, compatibilidade com dados antigos, testes automatizados e validação visual em web e Android. Ao terminar, informe arquivos alterados, regras implementadas, testes executados, riscos e próximos passos. Não antecipe a Fase 3 enquanto os portões de qualidade das fases anteriores não estiverem aprovados.",
        fill="EAF3FF",
        accent=BLUE,
    )
    doc.add_paragraph(
        "Para iniciar um ponto específico, acrescente ao final do prompt: “Implemente agora o Sprint N — [nome do sprint] e, se solicitado, publique API, web e APK ao concluir”."
    )

    add_heading(doc, "15. Resultado esperado", 1)
    doc.add_paragraph(
        "Ao final do cronograma, o GabiruSystem deverá funcionar como um ERP operacional e comercial especializado em impressão 3D: do primeiro contato com o cliente até o recebimento, com planejamento de máquinas, materiais, custos, qualidade, arquivos e rastreabilidade em um fluxo único."
    )
    add_bullets(doc, [
        "Menos telas e menos cadastros duplicados.",
        "Custos e margens explicáveis por produto, mesa, kit e pedido.",
        "Produção planejada por prazo, capacidade e disponibilidade real.",
        "Cliente com aprovação e acompanhamento simples.",
        "SaaS seguro, multiempresa e sustentável para crescer por integrações.",
    ])

    # Keep headings with the next paragraph and prevent orphaned table rows where possible.
    for table in doc.tables:
        for row in table.rows:
            for cell in row.cells:
                for paragraph in cell.paragraphs:
                    paragraph.paragraph_format.keep_together = True
    for paragraph in doc.paragraphs:
        if paragraph.style and paragraph.style.name.startswith("Heading"):
            paragraph.paragraph_format.keep_with_next = True

    doc.core_properties.title = "Plano de Evolução e Cronograma de Implementação — GabiruSystem"
    doc.core_properties.subject = "Guia executável para implementação posterior pelo Codex"
    doc.core_properties.author = "GabiruSystem"
    doc.core_properties.keywords = "GabiruSystem, cronograma, roadmap, Flutter, .NET, MongoDB, Codex"
    doc.core_properties.comments = "Documento de planejamento técnico e funcional."

    doc.save(OUTPUT)
    print(OUTPUT)


if __name__ == "__main__":
    build_document()
