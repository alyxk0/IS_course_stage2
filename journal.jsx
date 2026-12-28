import React,{useEffect,useState} from 'react'
import {createRoot} from 'react-dom/client'

async function request(path,data){
  const res=await fetch('/api/'+path,data?{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-TOKEN':me.csrf},body:JSON.stringify(data)}:{})
  if(res.redirected){location.reload();throw Error('Войдите снова')}
  const text=await res.text()
  if(!res.ok)throw Error(text.startsWith('{')?'Нет доступа или неверные параметры':text)
  return text?JSON.parse(text):null
}
let me
const options=(rows,key,name)=>[...new Map(rows.map(r=>[r[key],r[name]]))].map(([id,title])=><option key={id} value={id}>{title}</option>)
function Settings(){
  const forms={
    term:['Семестр','Год','Семестр (1 или 2)'],
    discipline:['Дисциплина',null,null,null,'Код и название через пробел'],
    stream:['Поток','term',null,null,'Код'],
    study_group:['Группа','stream',null,null,'Код'],
    offering:['Дисциплина потока','discipline','stream'],
    enrollment:['Студент группы','study_group','account'],
    practice:['Журнал и практик','offering','study_group','account'],
    lecturer:['Лектор','offering','account'],
    lab:['Лабораторная работа','offering','Номер',null,'Название','Максимальный балл']
  }
  const [kind,pick]=useState('term')
  const labels={account:'Участник',term:'Период',stream:'Поток',study_group:'Группа',discipline:'Дисциплина',offering:'Дисциплина потока'}
  async function submit(e){
    e.preventDefault()
    try{await request('settings',{kind,...Object.fromEntries(new FormData(e.target))});location.reload()}catch(err){alert(err.message)}
  }
  return <section><h2>Настройки журналов</h2>
    <select value={kind} onChange={e=>pick(e.target.value)}>{Object.entries(forms).map(([k,f])=><option value={k} key={k}>{f[0]}</option>)}</select>
    <form key={kind} onSubmit={submit}>{forms[kind].slice(1).map((field,i)=>{
      const name=['first','second','third','title','limit'][i]
      return field&&<label key={name}>{labels[field]||field}
        {me[field]?<select name={name} required>{me[field].map(x=><option key={x.id} value={x.id}>{x.id} · {x.full_name||x.title||x.code||(x.academic_year?x.academic_year+' / '+x.semester:me.discipline.find(d=>d.id===x.discipline_id).title+' / поток №'+x.stream_id)}</option>)}</select>:
        <input required name={name} type={i===3?'text':'number'} step={i===4?0.01:1} min="1"/>}</label>
    })}<button>Сохранить</button></form>
    {['term','discipline','stream','study_group','offering','lab_work','enrollment','lecturer_assignment','practitioner_assignment'].map(k=><details key={k}><summary>{labels[k]||({lab_work:'Работы',enrollment:'Состав групп',lecturer_assignment:'Лекторы',practitioner_assignment:'Практики'})[k]}</summary>
      <table><thead><tr>{Object.keys(me[k][0]||{}).map(h=><th key={h}>{h}</th>)}</tr></thead><tbody>{me[k].map((r,i)=><tr key={i}>{Object.values(r).map((v,n)=><td key={n}>{v}</td>)}</tr>)}</tbody></table></details>)}</section>
}
function Journal(){
  const journals=me.journals
  const [off,choose]=useState(journals[0]?.offering_id)
  const [rows,setRows]=useState([]),[group,G]=useState(''),[lab,L]=useState(''),[student,S]=useState('')
  const [cell,edit]=useState(null),[history,H]=useState([]),[error,E]=useState('')
  const editable=r=>journals.some(j=>j.offering_id===off&&j.group_id===r.group_id&&j.can_edit)
  useEffect(()=>{
    if(!off)return
    let active=true, timer
    async function refresh(){
      try{const data=await request('rows?offering='+off);if(active)setRows(data)}
      catch(e){if(active)E(e.message)}
      finally{if(active)timer=setTimeout(refresh,3000)}
    }
    refresh()
    return ()=>{active=false;clearTimeout(timer)}
  },[off])
  const visible=rows.filter(r=>(!group||r.group_id==group)&&(!lab||r.lab_no==lab)&&r.student_name.toLowerCase().includes(student.toLowerCase()))
  const people=[...new Map(visible.map(r=>[r.group_id+'-'+r.student_id,r])).values()]
  const labs=[...new Map(visible.map(r=>[r.lab_no,r])).values()]
  const same=(a,b)=>a.student_id===b.student_id&&a.group_id===b.group_id
  function key(r){return {offering:off,student:r.student_id,group:r.group_id,lab:r.lab_no}}
  async function open(r){
    E('');H([])
    try{H(await request('history?'+new URLSearchParams(key(r))));edit(r)}catch(e){E(e.message)}
  }
  async function save(e){
    e.preventDefault()
    const form=new FormData(e.target)
    try{
      await request('grade',{...key(cell),points:form.get('points'),comment:form.get('comment'),version:cell.version})
      edit(null);E('');setRows(await request('rows?offering='+off))
    }catch(err){E(err.message)}
  }
  function csv(){
    const data=[['Группа','Студент',...labs.map(l=>l.lab_title),'Итого'],...people.map(p=>[p.group_code,p.student_name,...labs.map(l=>visible.find(r=>same(p,r)&&l.lab_no===r.lab_no)?.points??''),p.total_points])]
    const quote=x=>'"'+String(x).replace(/^[=+@\-\t\r]/,"'$&").replaceAll('"','""')+'"'
    const a=document.createElement('a')
    a.href=URL.createObjectURL(new Blob(['\ufeff'+data.map(r=>r.map(quote).join(';')).join('\r\n')],{type:'text/csv'}))
    a.download='journal.csv';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000)
  }
  return <><header><b>Журналы</b><span>{me.full_name}</span><form action="/logout" method="post"><input type="hidden" name="_csrf" value={me.csrf}/><button>Выйти</button></form></header>
  {me.is_admin&&<Settings/>}
  {!cell&&error&&<p role="alert">{error}</p>}
  {off?<><section className="controls">
    <select aria-label="Дисциплина" value={off} onChange={e=>{choose(+e.target.value);G('');L('');S('');setRows([])}}>
    {options(journals.map(j=>({...j,label:j.discipline+' · '+j.academic_year+' / '+j.semester+' · '+j.stream_code})),'offering_id','label')}</select>
    <select aria-label="Группа" value={group} onChange={e=>G(e.target.value)}><option value="">Все группы</option>{options(rows,'group_id','group_code')}</select>
    <input placeholder="Студент" value={student} onChange={e=>S(e.target.value)}/>
    <select aria-label="Работа" value={lab} onChange={e=>L(e.target.value)}><option value="">Все работы</option>{options(rows,'lab_no','lab_title')}</select>
    <button onClick={csv}>Скачать CSV</button></section>
    <div className="grid"><table><thead><tr><th>Группа</th><th>Студент</th>{labs.map(l=><th key={l.lab_no}>{l.lab_no}. {l.lab_title}<small>из {l.max_points}</small></th>)}<th>Итого за курс</th></tr></thead>
    <tbody>{people.map(p=><tr key={p.group_id+'-'+p.student_id}><td>{p.group_code}</td><td>{p.student_name}</td>
    {labs.map(l=>{const r=visible.find(v=>same(p,v)&&v.lab_no===l.lab_no)
    return <td key={l.lab_no}><button title={r.comment||'Открыть оценку'} className={editable(r)?'edit':'view'} onClick={()=>open(r)} onKeyDown={e=>{
      const dir={ArrowLeft:[0,-1],ArrowRight:[0,1],ArrowUp:[-1,0],ArrowDown:[1,0]}[e.key]
      if(dir){e.preventDefault();const td=e.currentTarget.parentElement,tr=td.parentElement
      tr.parentElement.rows[tr.sectionRowIndex+dir[0]]?.cells[td.cellIndex+dir[1]]?.querySelector('button')?.focus()}
    }}>{r.points??'—'}{r.comment?' *':''}</button></td>})}
    <td><b>{p.total_points}</b></td></tr>)}</tbody></table></div>
    <p>{!people.length?'Нет строк для выбранных условий.': 'Откройте ячейку для просмотра истории. Звёздочкой отмечены комментарии.'}</p>
    </>:!me.is_admin&&<p>Нет доступных журналов.</p>}
    {cell&&<div className="shade"><section role="dialog"><h2>{cell.student_name} · {cell.lab_title}</h2>
      {editable(cell)?<form onSubmit={save}><label>Баллы из {cell.max_points}<input autoFocus required type="number" step=".01" min="0" max={cell.max_points} name="points" defaultValue={cell.points??''}/></label>
      <label>Комментарий<input name="comment" maxLength="2000" defaultValue={cell.comment||''}/></label><button>Сохранить</button></form>:<p>{cell.points??'Без оценки'} {cell.comment}</p>}
      {error&&<p role="alert">{error}</p>}
      <h3>История</h3>{history.map(h=><p key={h.version}>{new Date(h.changed_at).toLocaleString('ru')} · {h.full_name} · {h.old_points??'—'} → {h.new_points} {h.new_comment}</p>)}
      <button onClick={()=>{edit(null);E('')}}>Закрыть</button></section></div>}
  </>
}
const root=createRoot(document.getElementById('root'))
request('me').then(data=>{me=data;root.render(<Journal/>)}).catch(e=>root.render(<p>{e.message}</p>))
