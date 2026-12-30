const $=id=>document.getElementById(id),txt=(id,t)=>$(id).textContent=t,show=(id,b)=>$(id).hidden=!b;
let policies={},data=[],op,u,busy=false;
const labels={teste:'Criar teste',limite:'Alterar limite',criar:'Criar conta',renovar:'Renovar',bloquear:'Bloquear',liberar:'Desbloquear',senha:'Nova senha',remover:'Excluir'};
async function api(op,extra={}){
 const r=await fetch('/api',{method:'POST',signal:AbortSignal.timeout(op==='tool'?25000:12000),headers:{'Content-Type':'application/json'},body:JSON.stringify({op,...extra})});
 if(r.status===401){show('login',true);show('panel',false);show('exit',false);$('dlg').close();data=[];txt('rows','');txt('events','');if(op==='status')return}
 const d=await r.json();if(!r.ok)throw Error(d.error);return d
}
function render(){
 let s=$('search').value.toLowerCase(),f=$('filter').value;txt('rows','');
 for(const [name,state,date,count] of data){
 if(!name.includes(s)||f&&state!==f)continue;
 let row=document.createElement('div');row.className='line';
 row.innerHTML='<div><small>Usuário</small><b></b></div><div><span></span></div><div><small>Vencimento</small><b></b></div><div><small>Em uso / limite</small><b></b></div><button>Gerenciar</button>';
 row.querySelectorAll('b').forEach((b,i)=>b.textContent=[name,date,count+' / '+(policies[name]?.limit||'∞')][i]);
 let badge=row.querySelector('span');badge.textContent=state;badge.className='pill'+(state==='Ativo'?'':' off');
 let b=row.querySelector('button');if(name==='secondvpn'){b.disabled=true;b.textContent='Protegida'}else b.onclick=()=>openBox(name,state);
 $('rows').append(row)}
 if(!$('rows').children.length)txt('rows','Nenhuma conta encontrada.')
}
async function refresh(){
 try{txt('stamp','Atualizando…');let d=await api('status');if(!d)return;show('panel',true);show('exit',true);show('login',false);txt('msg','');data=d.contas;policies=d.policies;
 $('cards').innerHTML=[['Contas',data.length],['Sessões SSH',data.reduce((a,r)=>a+r[3],0)],['Memória',d.ram+'%'],['Disco',d.disco+'%']].map(([k,v])=>'<article><small>'+k+'</small><strong>'+v+'</strong></article>').join('');
 txt('events',d.events.join('')||'Nenhuma alteração.');txt('stamp','Atualizado às '+new Date().toLocaleTimeString('pt-BR'));render()
 }catch(e){txt('stamp','Dados desatualizados. Confira a internet e toque em Atualizar.');txt('msg','Não foi possível consultar o servidor.')}
}
function openBox(name,state){
 u=name;txt('title',name);txt('ops','');txt('hint','Escolha uma ação.');show('edit',false);show('secret',false);
 for(let k of ['limite','renovar',state==='Bloqueado'?'liberar':'bloquear','senha','remover']){
 let b=document.createElement('button');b.textContent=labels[k];if(k==='remover')b.className='danger';b.onclick=()=>action(k);$('ops').append(b)}
 $('dlg').showModal()
}
function action(k){
 op=k;txt('ops','');txt('error','');show('edit',true);show('secret',false);txt('title',labels[k]);txt('save',labels[k]);
 let create=k==='criar'||k==='teste',del=k==='remover',days=create||k==='renovar';
 show('dayslabel',days);$('days').disabled=!days;$('days').value=k==='teste'?5:30;$('days').max=k==='teste'?1440:3650;txt('unit',k==='teste'?'Minutos a partir da criação':'Dias de validade');show('caplabel',create||k==='limite');$('cap').disabled=!(create||k==='limite');$('cap').value=create?1:policies[u]?.limit||0;
 show('userlabel',create||del);$('user').disabled=!(create||del);$('user').value=create?'vx_':'';
 txt('hint',create?'Use vx_ seguido de letras minúsculas, números ou _.':del?'Digite '+u+' para excluir a conta definitivamente.':u+' · '+({limite:'Reduzir o limite encerra as conexões mais recentes em excesso.',renovar:policies[u]?.end?'Converte o teste em conta por dias a partir de hoje.':'Somar dias à validade atual ou a partir de hoje se vencida.',bloquear:'Encerra as sessões atuais.',liberar:'Permite o acesso se estiver no prazo.',senha:'Encerra as sessões e invalida a senha atual.'})[k]);
 if(!$('dlg').open)$('dlg').showModal()
}
$('edit').onsubmit=async e=>{
 e.preventDefault();if(busy)return;if(op==='remover'&&$('user').value!==u)return txt('error','Nome diferente.');
 busy=true;$('save').disabled=true;$('close').disabled=true;
 try{let r=await api(op,{user:(op==='criar'||op==='teste')?$('user').value:u,days:$('days').value,limit:$('cap').value});
 if(r.login){show('edit',false);show('secret',true);txt('title','Acesso SecondVPN');txt('hint','__IP__:22. Guarde o acesso agora. Ele só aparece uma vez.');txt('key',r.login);txt('copy','Copiar acesso')}else $('dlg').close();await refresh()
 }catch(e){txt('error',e.message)}finally{busy=false;$('save').disabled=false;$('close').disabled=false}
};
$('login').onsubmit=async e=>{e.preventDefault();try{await api('login',{pass:$('pw').value});txt('bad','');await refresh()}catch(e){txt('bad',e.message)}finally{$('pw').value=''}};
$('dlg').oncancel=e=>{if(busy)e.preventDefault()};$('dlg').onclose=()=>txt('key','');
$('close').onclick=()=>$('dlg').close();$('trial').onclick=()=>action('teste');$('add').onclick=()=>action('criar');
$('copy').onclick=async()=>{await navigator.clipboard.writeText($('key').textContent);txt('copy','Copiado')};
$('exit').onclick=async()=>{try{await api('logout');location.reload()}catch(e){txt('stamp','Sem conexão. Reconecte e toque em Sair novamente.')}};$('search').oninput=render;$('filter').onchange=render;$('refresh').onclick=refresh;refresh()
setInterval(()=>{if(!document.hidden&&!$('panel').hidden&&!$('dlg').open&&!busy)refresh()},20000);

// VXTOOLS-BEGIN
;(()=>{
 const tools=$('tools');
 function reset(){
  tools.open=false;
  tools.querySelectorAll('input').forEach(el=>el.value='');
  tools.querySelectorAll('output').forEach(el=>el.textContent='');
 }
 new MutationObserver(()=>{if($('panel').hidden)reset()}).observe($('panel'),{attributes:true,attributeFilter:['hidden']});
 async function call(card,payload){
  const out=card.querySelector('output');
  const controls=card.querySelectorAll('input,button');
  controls.forEach(b=>b.disabled=true);
  out.removeAttribute('data-error');out.textContent=payload.tool==='speed'?'Medindo a conexão…':'Consultando…';
  try{
   const d=await api('tool',payload);
   if(d.error)throw Error(d.error);
   if(!$('panel').hidden)out.textContent=d.text;
   return d;
  }catch(e){
   if(!$('panel').hidden){out.textContent=e.name==='Error'?e.message:'Sem resposta. Tente novamente.';out.setAttribute('data-error','')}
  }finally{controls.forEach(b=>b.disabled=false)}
 }
 for(const tool of ['speed','ssh','logs'])$(tool).onclick=()=>call($(tool).parentElement,{tool});
 $('dnsForm').onsubmit=e=>{e.preventDefault();call(e.target.parentElement,{tool:'dns',host:$('dnsHost').value.trim()})};
 for(const role of ['status','teste']){
  const card=$(role+'Bot'),monitor=role==='status';
  card.innerHTML='<small>'+(monitor?'03':'04')+' / TELEGRAM</small><h2>'+(monitor?'Bot de monitoramento':'Bot de testes SSH')+'</h2><p>'+(monitor?'/status e /online mostram o uso da VPS.':'/teste gera acesso por 15 minutos com uma sessão.')+'</p><button>Ver estado</button><button hidden></button><output aria-live="polite"></output><details><summary>Configurar bot</summary><form autocomplete="off"><label>Seu ID numérico do Telegram<input name="owner" required inputmode="numeric" pattern="[1-9][0-9]{0,15}"></label><label>Token do BotFather<input type="password" autocomplete="new-password" name="key" required maxlength="100"></label><p>Use um bot exclusivo e seu próprio ID. Só esse usuário terá acesso.</p><button class="primary">Salvar e ativar</button></form></details>';
  const [check,toggle]=card.querySelectorAll('button'),form=card.querySelector('form');
  async function bot(action,extra={}){
   const d=await call(card,{tool:'bot',role,action,...extra});
   if(!d)return;
   if(action==='configure'){form.reset();card.querySelector('details').open=false;toggle.hidden=true;return}
   toggle.hidden=!d.configured;toggle.textContent=d.active?'Desligar':'Ligar';
   toggle.onclick=()=>{if(confirm(toggle.textContent+' este bot?'))bot(d.active?'disable':'enable')};
  }
  check.onclick=()=>bot('state');
  form.onsubmit=e=>{
   e.preventDefault();
   const owner=form.elements.owner.value,key=form.elements.key;
   if(!confirm('Permitir acesso somente ao ID '+owner+' e substituir a configuração deste bot?'))return;
   const token=key.value.trim();key.value='';bot('configure',{owner,token});
  };
  tools.addEventListener('toggle',()=>{if(!tools.open)form.reset()});
 }
})();
// VXTOOLS-END
