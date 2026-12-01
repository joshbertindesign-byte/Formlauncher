import openpyxl, datetime, sys
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.worksheet.datavalidation import DataValidation
from openpyxl.worksheet.formula import ArrayFormula
from openpyxl.formatting.rule import FormulaRule
from openpyxl.worksheet.properties import PageSetupProperties
from openpyxl.utils import get_column_letter
def build(path, sample=False):
    wb=openpyxl.Workbook()
    head=PatternFill('solid',fgColor='1F5FBF'); hf=Font(bold=True,color='FFFFFF'); thin=Side(style='thin',color='C9CFD6')
    box=Border(left=thin,right=thin,top=thin,bottom=thin); inp=PatternFill('solid',fgColor='FFFBE6'); note=PatternFill('solid',fgColor='EEF2F7')
    ws=wb.active; ws.title='Read me first'
    lines=[('Production schedule: the uniform sheet (DRAFT v4)',True),('',False),
    ('One row = one NEED for the week: a profile and colour, how many racks for the WEEK, on which line, and the days it is expected to run.',False),
    ('Fill the yellow cells only. Pick from the drop-down lists wherever there is one: do not type a different spelling.',False),('',False),
    ('How to fill it in',True),
    ('1. Type the Monday of the week in the yellow box at the top of the Schedule sheet, and a week note if you want one.',False),
    ('2. One row per profile and colour. If a line runs two colours, use two rows.',False),
    ('3. Line: pick it, or leave it empty. An empty line means "suggested line: none"; the supervisors assign it on Monday.',False),
    ('4. Colour is the colour of the profile. Weather stripping is its own choice (None, White, Black or Gray). Source is Virgin or Regrind.',False),
    ('5. Material is PVC or CPVC. Mix is for Capstock Black, Capstock Bronze and similar mixes. "Trial run" is a tick.',False),
    ('6. Racks (week) is the TOTAL for the week for this need, not per day. Put an x under each day you expect it to run: the need repeats on those days until it is done.',False),
    ('7. Anything else goes in Note. Edit mid-week as you like. Keep the Need ID in column A (it is worked out for you): the platform updates the same need when the sheet is imported again.',False),
    ('8. The "Week grid (print)" sheet is built from the Schedule sheet and is ready to print (landscape, one page). Do not type on it.',False),('',False),
    ('What the platform does with it',True),
    ('The sheet is imported in the app (Admin > Schedule import). Every row is checked and any problem is listed in plain words BEFORE anything is saved. Nothing is retyped. The app shows the same week grid on a board and the schedule display.',False),
    ("The lists on the Lists sheet are copied from the platform, so they never drift. (In this draft they hold the values from the one old week supplied and from the owner's answers.)",False),('',False),
    ('This is a draft for review. The Example sheet shows the old week converted to this layout.',False)]
    for i,(t,b) in enumerate(lines,1):
        c=ws.cell(row=i,column=1,value=t); c.font=Font(bold=b,size=14 if i==1 else 11); c.alignment=Alignment(wrap_text=True,vertical='top')
    ws.column_dimensions['A'].width=125
    ls=wb.create_sheet('Lists')
    cols={'Lines':[f'Line {n}' for n in range(1,10)],'Profiles':['8175-192','826-13','819-192','816-196','805-179','500-234','817-212','14067-200','14134-208','803-177'],
    'Colours':['White','Black','Almond','Desert Sand','Gray'],'Materials':['PVC','CPVC'],'Mix':['Capstock Black','Capstock Bronze'],
    'Weather stripping':['None','White','Black','Gray'],'Source':['Virgin','Regrind'],'Priority':[1,2,3],'Yes':['Yes']}
    for j,(k,v) in enumerate(cols.items(),1):
        c=ls.cell(row=1,column=j,value=k); c.fill=head; c.font=hf
        for i,x in enumerate(v,2): ls.cell(row=i,column=j,value=x)
        ls.column_dimensions[get_column_letter(j)].width=20
    ls.cell(row=1,column=11,value='These lists come from the platform (draft values).').font=Font(italic=True)
    sc=wb.create_sheet('Schedule',1)
    sc['A1']='PRODUCTION SCHEDULE'; sc['A1'].font=Font(bold=True,size=14)
    sc['A2']='Week starts (Monday):'; sc['A2'].font=Font(bold=True)
    sc['C2'].fill=inp; sc['C2'].number_format='mm/dd/yyyy'; sc['C2'].border=box
    sc['D2']='<- type the Monday date'; sc['D2'].font=Font(italic=True,color='5B6470')
    sc['A3']='Week note:'; sc['A3'].font=Font(bold=True); sc['C3'].fill=inp; sc.merge_cells('C3:S3'); sc['C3'].border=box
    H=['Need ID','Priority','Line','Profile','Colour','Weather stripping','Material','Mix','Source','Racks (week)','Mon','Tue','Wed','Thu','Fri','Sat','Sun','Trial run','Note','Check','Text for the week grid']
    for j,h in enumerate(H,1):
        c=sc.cell(row=5,column=j,value=h); c.fill=head; c.font=hf; c.alignment=Alignment(horizontal='center',vertical='center',wrap_text=True); c.border=box
    sc.row_dimensions[5].height=32
    N=40; R0=6; R1=R0+N-1
    for r in range(R0,R1+1):
        for j in range(1,len(H)+1):
            c=sc.cell(row=r,column=j); c.border=box
            if j not in (1,20,21): c.fill=inp
        sc.cell(row=r,column=1,value=f'=IF(D{r}="","",TEXT($C$2,"yyyymmdd")&"-"&TEXT(ROW()-{R0-1},"00"))').fill=note
        sc.cell(row=r,column=20,value=f'=IF(D{r}="","",IF(OR(E{r}="",J{r}="",COUNTIF(K{r}:Q{r},"x")=0),"missing: colour, racks or days",""))').fill=note
        sc.cell(row=r,column=21,value=(f'=IF(D{r}="","",D{r}&" "&E{r}&IF(AND(F{r}<>"",F{r}<>"None")," + "&F{r}&" W/S","")&IF(G{r}="CPVC"," CPVC","")&IF(H{r}<>""," "&H{r},"")&IF(I{r}="Regrind"," regrind","")&IF(R{r}="Yes"," TRIAL","")&IF(J{r}<>""," ("&J{r}&IF(J{r}=1," rack"," racks")&"/wk)",""))')).fill=note
        for j in range(11,19): sc.cell(row=r,column=j).alignment=Alignment(horizontal='center')
    def dv(formula,col,msg):
        v=DataValidation(type='list',formula1=formula,allow_blank=True,showErrorMessage=True,errorTitle='Pick from the list',error=msg)
        sc.add_data_validation(v); v.add(f'{col}{R0}:{col}{R1}')
    dv('=Lists!$H$2:$H$4','B','Priority is 1, 2 or 3.'); dv('=Lists!$A$2:$A$10','C','Pick a line, or leave empty.')
    dv('=Lists!$B$2:$B$11','D','Pick a profile from the list. If it is new, ask the supervisor to add it to the platform.')
    dv('=Lists!$C$2:$C$6','E','Pick a colour from the list.'); dv('=Lists!$F$2:$F$5','F','None, White, Black or Gray.')
    dv('=Lists!$D$2:$D$3','G','PVC or CPVC.'); dv('=Lists!$E$2:$E$3','H','Pick a mix, or leave empty.'); dv('=Lists!$G$2:$G$3','I','Virgin or Regrind.'); dv('=Lists!$I$2:$I$2','R','Yes, or leave empty.')
    xv=DataValidation(type='list',formula1='"x"',allow_blank=True,showErrorMessage=True,errorTitle='Days',error='Type x, or leave empty.'); sc.add_data_validation(xv); xv.add(f'K{R0}:Q{R1}')
    nv=DataValidation(type='whole',operator='between',formula1='0',formula2='1000',allow_blank=True,showErrorMessage=True,errorTitle='Racks',error='A whole number of racks for the week.'); sc.add_data_validation(nv); nv.add(f'J{R0}:J{R1}')
    sc.conditional_formatting.add(f'T{R0}:T{R1}',FormulaRule(formula=[f'LEN($T{R0})>0'],fill=PatternFill('solid',bgColor='FFD6D6')))
    for col,w in zip('ABCDEFGHIJKLMNOPQRSTU',[14,9,10,13,13,13,9,16,9,10,5,5,5,5,5,5,5,9,30,28,48]): sc.column_dimensions[col].width=w
    sc.freeze_panes='A6'
    g=wb.create_sheet('Week grid (print)',2)
    g['A1']='="PRODUCTION SCHEDULE  week of "&IF(Schedule!$C$2="","(type the Monday)",TEXT(Schedule!$C$2,"mm/dd/yyyy"))'; g['A1'].font=Font(bold=True,size=16)
    g['A2']='=IF(Schedule!$C$3="","",Schedule!$C$3)'; g['A2'].font=Font(italic=True,size=11)
    days=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday']; dcols='KLMNOPQ'
    for j,h in enumerate(['Line']+days+['Priority'],1):
        c=g.cell(row=4,column=j,value=h); c.fill=head; c.font=Font(bold=True,color='FFFFFF',size=12); c.alignment=Alignment(horizontal='center',vertical='center'); c.border=box
    g.row_dimensions[4].height=24
    rng=lambda col: f'Schedule!${col}${R0}:${col}${R1}'
    cellfont=Font(size=11)
    for i in range(9):
        r=5+i; c=g.cell(row=r,column=1,value=f'Line {i+1}'); c.font=Font(bold=True,size=12); c.alignment=Alignment(vertical='top')
        for k,dc in enumerate(dcols):
            ref=f'{get_column_letter(2+k)}{r}'
            g[ref]=ArrayFormula(ref,f'=_xlfn.TEXTJOIN(CHAR(10),TRUE,IF(({rng("C")}=$A{r})*({rng(dc)}="x"),{rng("U")},""))'); g[ref].alignment=Alignment(wrap_text=True,vertical='top'); g[ref].font=cellfont
        pref=f'I{r}'
        g[pref]=ArrayFormula(pref,f'=IF(COUNTIF({rng("C")},$A{r})=0,"",MIN(IF({rng("C")}=$A{r},{rng("B")})))'); g[pref].alignment=Alignment(horizontal='center',vertical='top'); g[pref].font=Font(size=12,bold=True)
        for j in range(1,10): g.cell(row=r,column=j).border=box
        g.row_dimensions[r].height=66
    r=14; c=g.cell(row=r,column=1,value='No line yet'); c.font=Font(bold=True,italic=True,size=11); c.alignment=Alignment(vertical='top',wrap_text=True)
    for k,dc in enumerate(dcols):
        ref=f'{get_column_letter(2+k)}{r}'
        g[ref]=ArrayFormula(ref,f'=_xlfn.TEXTJOIN(CHAR(10),TRUE,IF(({rng("C")}="")*({rng("D")}<>"")*({rng(dc)}="x"),{rng("U")},""))'); g[ref].alignment=Alignment(wrap_text=True,vertical='top'); g[ref].font=cellfont
    for j in range(1,10): g.cell(row=r,column=j).border=box
    g.row_dimensions[r].height=52
    g.column_dimensions['A'].width=12
    for k in range(7): g.column_dimensions[get_column_letter(2+k)].width=26
    g.column_dimensions['I'].width=9
    g.page_setup.orientation='landscape'; g.sheet_properties.pageSetUpPr=PageSetupProperties(fitToPage=True); g.page_setup.fitToWidth=1; g.page_setup.fitToHeight=1
    g.print_area='A1:I14'
    ex=wb.create_sheet('Example (old week)')
    ex['A1']='The old week, converted (racks are the WEEK total for the need; the days are where it is expected to run). SS is ignored for now (kept in the note).'; ex['A1'].font=Font(bold=True)
    EH=['Priority','Line','Profile','Colour','Weather stripping','Material','Mix','Source','Racks (week)','Days','Trial run','Note','Original text in the old sheet']
    for j,h in enumerate(EH,1):
        c=ex.cell(row=3,column=j,value=h); c.fill=head; c.font=hf; c.alignment=Alignment(wrap_text=True); c.border=box
    rows=[
    (1,'Line 1','8175-192','Black','None','CPVC','','Virgin',2,'Mon-Tue','','','8175-192" blk CPVC 2 racks'),
    (1,'Line 1','826-13','White','None','PVC','','Virgin',2,'Wed-Thu','','"SS" in the old text (ignored for now); 1 of 3 rows (all colours)','826-13" all colors 2 SS white 1 DS 1 AL'),
    (1,'Line 1','826-13','Desert Sand','None','PVC','','Virgin',1,'Wed-Thu','','2 of 3 rows','(same cell)'),
    (1,'Line 1','826-13','Almond','None','PVC','','Virgin',1,'Wed-Thu','','3 of 3 rows','(same cell)'),
    (1,'Line 2','819-192 and 816-196','White','None','PVC','','Virgin','','Mon-Thu','','Two profiles on one line: two rows; racks not stated','V819-192"  V-816-196" White'),
    (1,'Line 3','819-192 and 816-196','(White)','None','PVC','','Virgin','','Mon-Thu','','Two profiles: two rows; racks not stated','819/819/192"  816-196"'),
    (1,'Line 4','805-179','White','None','PVC','','Virgin',15,'Mon-Thu','','15 racks for the week','805-179" white 15 racks'),
    (1,'Line 5','500-234','Black','None','PVC','','Virgin',20,'Mon-Thu','','','500-234" Black 20 Racks'),
    (3,'Line 6','817','','None','CPVC','','Virgin','','Mon','Yes','"trail run" read as trial run','817 CPVC trail run'),
    (3,'Line 6','817-212','White','None','PVC','','Regrind','','Tue-Thu','','racks not stated','817-212" White regrind'),
    (2,'Line 7','14067-200','White','None','PVC','','Virgin',30,'Wed','','','14067-200" white 30 racks'),
    (2,'Line 7','14067-200','Desert Sand','None','PVC','','Virgin',3,'Thu','','','14067-200" DS 3 racks'),
    (1,'Line 8','14134-208','White','None','PVC','','Virgin',20,'Wed-Thu','','','14134-208" white 20 racks'),
    (1,'Line 9','803-177','White','White','PVC','','Virgin',20,'Mon-Thu','','"W/W/S" read as white weather stripping','803-177" white  W/W/S  20 racks'),
    ('','(notes row)','','','','','','','','','','A plant note (cleaning and maintenance cover), not a need: keep it in the Week note','Notes')]
    for i,rw in enumerate(rows,4):
        for j,v in enumerate(rw,1):
            c=ex.cell(row=i,column=j,value=v); c.border=box; c.alignment=Alignment(wrap_text=True,vertical='top')
    for col,w in zip('ABCDEFGHIJKLM',[8,11,20,14,14,9,10,9,12,10,9,44,40]): ex.column_dimensions[col].width=w
    for n in ['Schedule','Example (old week)','Read me first']:
        w=wb[n]; w.page_setup.orientation='landscape'; w.sheet_properties.pageSetUpPr=PageSetupProperties(fitToPage=True); w.page_setup.fitToWidth=1; w.page_setup.fitToHeight=0
    if sample:
        sc['C2']=datetime.date(2026,11,2); sc['C3']='Night shift clean mezzanine; maintenance on call'
        data=[('Line 1',1,'8175-192','Black','None','CPVC','','Virgin',2,'Mon,Tue'),('Line 1',1,'826-13','White','None','PVC','','Virgin',2,'Wed,Thu'),('Line 1',1,'826-13','Desert Sand','None','PVC','','Virgin',1,'Wed,Thu'),
              ('Line 4',1,'805-179','White','None','PVC','','Virgin',15,'Mon,Tue,Wed,Thu'),('Line 6',3,'817-212','White','None','PVC','','Regrind',None,'Tue,Wed,Thu'),('Line 9',1,'803-177','White','White','PVC','','Virgin',20,'Mon,Tue,Wed,Thu'),
              (None,2,'500-234','Black','None','PVC','','Virgin',20,'Mon,Tue,Wed,Thu')]
        dmap={'Mon':'K','Tue':'L','Wed':'M','Thu':'N','Fri':'O','Sat':'P','Sun':'Q'}
        for i,(ln,pr,pf,co,ws_,ma,mx,src,rk,dys) in enumerate(data,R0):
            for col,v in zip('CBDEFGHIJ',(ln,pr,pf,co,ws_,ma,mx,src,rk)):
                if v not in (None,''): sc[f'{col}{i}']=v
            for d in dys.split(','): sc[f'{dmap[d]}{i}']='x'
    wb.save(path)
S=''
build(S+'uniform-sheet-draft-v4.xlsx'); print('built')
