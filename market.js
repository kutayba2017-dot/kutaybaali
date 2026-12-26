/* CREVA: packages and price offers, job opportunities, events, home showcase, work viewer.
   Loaded before the main script of index.html; uses its helpers (sb, U, esc, num, ...) at call time. */
var PKGS=[],MYQ=[],JOBS=null,APPS=[],EVS=null,LB=null;

function today(){var d=new Date();return new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,10)}
function latin(v){return String(v||'').replace(/[٠-٩]/g,function(d){return '٠١٢٣٤٥٦٧٨٩'.indexOf(d)}).replace(/[۰-۹]/g,function(d){return '۰۱۲۳۴۵۶۷۸۹'.indexOf(d)})}
function okPhone(v){return /^(\+964|00964|964|0)?7[3-9][0-9]{8}$/.test(latin(v).replace(/[\s()\-]/g,''))}
function strong(w){return w.length>=8&&/[A-Za-zء-ي]/.test(w)&&/[0-9٠-٩]/.test(w)}
function proBy(id){return ALLP.filter(function(x){return x.id==id})[0]||L().filter(function(x){return x.id==id})[0]}
function busy(f,on){var b=f.querySelector('button');if(b)b.disabled=on}

/* ---- confirmation window ---- */
function closeAsk(){var e=document.getElementById('cfm');if(e)e.remove()}
function ask(title,text,yes,cb){closeAsk();
document.body.insertAdjacentHTML('beforeend','<div id="cfm" class="ov" role="dialog" aria-modal="true"><div class="card cfmb"><h3>'+title+'</h3><p class="mu">'+text+'</p><div class="tb"><button type="button" class="btn" id="cfy">'+yes+'</button><button type="button" class="btn o" id="cfn">تراجع</button></div></div></div>');
document.getElementById('cfn').onclick=closeAsk;document.getElementById('cfn').focus();
document.getElementById('cfy').onclick=function(){closeAsk();cb()};
document.getElementById('cfm').onclick=function(e){if(e.target.id=='cfm')closeAsk()}}

/* ---- work viewer and home showcase ---- */
function shown(w){return (w.img&&w.scan=='ok')||!!w.vurl}
function openWork(id){var w=WORKS.filter(function(x){return x.id==id})[0];if(!w)return false;
var l=WORKS.filter(function(x){return x.pro==w.pro&&x.ok&&shown(x)});if(l.indexOf(w)<0)l=[w];LB={l:l,i:l.indexOf(w)};drawWork();return false}
function closeWork(){var e=document.getElementById('lbx');if(e)e.remove();LB=null}
function stepWork(d){if(!LB)return;LB.i=(LB.i+d+LB.l.length)%LB.l.length;drawWork()}
function drawWork(){var old=document.getElementById('lbx');if(old)old.remove();var w=LB.l[LB.i],p=proBy(w.pro);
var m=w.vurl?'<video src="'+esc(w.vurl)+'" controls autoplay playsinline controlslist="nodownload nofullscreen noremoteplayback" disablepictureinpicture oncontextmenu="return false"></video>':'<img src="'+esc(w.img)+'" alt="'+w.t+'">';
document.body.insertAdjacentHTML('beforeend','<div id="lbx" class="ov" role="dialog" aria-modal="true"><div class="lbb"><button type="button" class="lbc" aria-label="إغلاق" onclick="closeWork()">×</button><div class="wm lbm">'+m+'</div><div class="lbf"><div data-nt><b>'+(p?p.n:'')+'</b><div class="mu">'+w.t+'</div></div>'+(LB.l.length>1?'<div class="tb"><button type="button" class="btn o" onclick="stepWork(-1)">السابق</button><button type="button" class="btn o" onclick="stepWork(1)">التالي</button></div>':'')+(p?'<a class="btn" href="#/pro/'+p.id+'" onclick="closeWork()">الملف الكامل</a>':'')+'</div></div></div>');
document.getElementById('lbx').onclick=function(e){if(e.target.id=='lbx')closeWork()}}
addEventListener('keydown',function(e){if(e.key=='Escape'){closeWork();closeAsk()}});
addEventListener('hashchange',function(){closeWork();closeAsk()});
function showcase(){var ids=L().map(function(p){return p.id}),l=WORKS.filter(function(w){return w.ok&&ids.indexOf(w.pro)>=0&&shown(w)}).slice(0,8);if(!l.length)return '';
return '<section class="rv"><div class="sh2"><div>'+eb('من أعمال المحترفين')+'<h2>شاهد الجودة قبل أن تحجز</h2><p class="mu">اضغط على أي عمل لمشاهدته كاملاً، ثم افتح ملف صاحبه.</p></div></div><div class="shw">'+l.map(function(w){var p=proBy(w.pro);return '<button type="button" class="shi" onclick="openWork(\''+w.id+'\')"><span class="wm">'+(w.img?'<img src="'+esc(w.img)+'" alt="'+w.t+'" loading="lazy">':'<video src="'+esc(w.vurl)+'#t=0.1" muted playsinline preload="metadata"></video><i class="ply" aria-hidden="true">▶</i>')+'</span><b data-nt>'+(p?p.n:'')+'</b><span class="mu">'+(p?p.s:'')+'</span></button>'}).join('')+'</div></section>'}

/* ---- packages ---- */
function mpk(x){return{id:x.id,pro:x.pro_id,t:x.title,inc:x.includes,price:x.price,on:x.active}}
function proPk(id){return PKGS.filter(function(k){return k.pro==id&&k.on})}
function pkCard(k,extra){return '<div class="card pkc"><b data-nt>'+esc(k.t)+'</b><p class="mu" data-nt>'+esc(k.inc)+'</p><div class="pkpr"><b data-nt dir="ltr">'+num(k.price)+'</b> <span>دينار</span></div>'+extra+'</div>'}
function proPackages(p){var l=proPk(p.id);if(!l.length)return '';
return '<h2 style="margin-top:30px">باقات الأسعار</h2><div class="grid">'+l.map(function(k){return pkCard(k,'<a class="btn" href="#/book/'+p.id+'/'+k.id+'">احجز هذه الباقة</a>')}).join('')+'</div>'}
function myPackages(m){var l=PKGS.filter(function(k){return k.pro==m.id});
return '<section style="margin-top:30px"><div class="fm card"><h2>باقاتي</h2><p class="mu">أضف باقات جاهزة بسعر ثابت، مثل تصوير عرس. يستطيع الزبون حجزها مباشرة.</p>'+(l.length<6?'<form onsubmit="return savePkg(this)"><label>اسم الباقة</label><input name="t" minlength="2" maxlength="80" required><label>ماذا تشمل؟</label><textarea name="x" minlength="5" maxlength="800" required></textarea><label>السعر (دينار)</label><input name="p" type="number" min="50000" step="1000" required><div class="tb"><button class="btn">أضف الباقة</button></div></form>':'<p class="mu">وصلت للحد الأقصى: 6 باقات</p>')+'</div><div class="grid" style="margin-top:14px">'+l.map(function(k){return pkCard(k,'<button type="button" class="btn o" onclick="delPkg(\''+k.id+'\')">حذف</button>')}).join('')+'</div></section>'}
function savePkg(f){var m=mine();if(!m)return false;busy(f,true);
sb.from('packages').insert({pro_id:m.id,title:f.t.value.trim(),includes:f.x.value.trim(),price:+f.p.value}).select('includes').single().then(function(r){busy(f,false);if(r.error){toast(em(r,'تعذر الحفظ، راجع الحقول'));return}toast(hid(r.data.includes)?HIDMSG:'تمت إضافة الباقة');ld().then(route)});return false}
function delPkg(id){ask('حذف الباقة','هل أنت متأكد من حذف هذه الباقة؟','نعم، احذف',function(){sb.from('packages').delete().eq('id',id).then(function(r){r.error?toast('تعذر الحذف'):ld().then(route)})})}

/* ---- booking: a package at its fixed price, or a custom request priced by CREVA ---- */
function book(id,k){var p=L().filter(function(x){return x.id==id})[0];if(!p)return pros();
if(!U)return '<div class="fm card"><h2>احجز '+p.n+'</h2><p class="mu">سجّل الدخول أو أنشئ حساباً أولاً لإتمام الحجز.</p><a class="btn" href="#/login">دخول أو إنشاء حساب</a></div>';
var l=proPk(p.id),s=l.filter(function(x){return x.id==k})[0];
if(!s&&k!='custom'&&l.length)return '<section style="margin-top:36px"><h2>احجز '+p.n+'</h2><p class="mu">اختر باقة جاهزة، أو اطلب خدمة حسب احتياجك.</p><div class="grid">'+l.map(function(x){return pkCard(x,'<a class="btn" href="#/book/'+p.id+'/'+x.id+'">احجز هذه الباقة</a>')}).join('')+'<div class="card pkc"><b>طلب خاص</b><p class="mu">اكتب ما تحتاجه، ويصلك عرض سعر توافق عليه أو ترفضه.</p><a class="btn o" href="#/book/'+p.id+'/custom">اطلب عرض سعر</a></div></div></section>';
var top=s?'<div class="depb"><b data-nt>'+esc(s.t)+'</b><p class="mu" data-nt>'+esc(s.inc)+'</p><div><span>السعر:</span> <b data-nt dir="ltr">'+num(s.price)+'</b> <span>دينار</span></div></div>':'<p class="mu">اكتب تفاصيل ما تحتاجه. يصلك السعر في صفحة حجوزاتي، ولا تدفع شيئاً قبل أن توافق عليه.</p>';
return '<div class="bk2"><div class="card bkf"><h2>احجز '+p.n+'</h2>'+top+'<form onsubmit="return saveBook(this,\''+p.id+'\',\''+(s?s.id:'')+'\')"><label>المحافظة</label><select name="g" required>'+opts(GOV)+'</select><label>تاريخ المشروع</label><input name="d" type="date" min="'+today()+'" required><label>رقم الواتساب</label><input name="k" maxlength="30" inputmode="tel" dir="ltr" placeholder="07XXXXXXXXX" required><label>اسم المستخدم في إنستغرام (اختياري، يظهر للمحترف بعد دفع العربون)</label><input name="i" maxlength="60" dir="ltr" placeholder="username"><label>تفاصيل المشروع</label><textarea name="x" minlength="10" maxlength="1500" required></textarea><p class="mu" style="font-size:12px">لا تكتب أرقاماً أو حسابات تواصل هنا، تُخفى تلقائياً.</p><div class="tb"><button class="btn">'+(s?'أرسل الحجز':'أرسل الطلب')+'</button></div></form></div><aside class="pside card"><div style="display:flex;gap:14px;align-items:center"><div class="pav sm g'+hu(p.id)+'">'+ini(p)+'</div><div><b>'+p.n+'</b><div class="mu">'+p.s+' - '+p.g+'</div></div></div>'+(s?'<div class="depb"><div class="mu dl"><span>العربون:</span> <b data-nt dir="ltr">'+num(Math.round(s.price*DEP/100))+'</b> <span>دينار</span></div></div>':'')+'<h3 style="margin:22px 0 0;font-size:16px">خطوات الحجز</h3>'+stp()+'</aside></div>'}
function saveBook(f,pid,kid){var p=L().filter(function(x){return x.id==pid})[0],s=kid?PKGS.filter(function(x){return x.id==kid})[0]:null;
if(!f.d.value||f.d.value<today()){toast('اختر تاريخاً صحيحاً');return false}
if(!okPhone(f.k.value)){toast('رقم الهاتف غير صحيح');return false}
if(f.x.value.trim().length<10){toast('اكتب تفاصيل المشروع');return false}
if(f.i.value.trim()&&!ig(f.i.value)){toast('اسم مستخدم إنستغرام غير صالح');return false}
var o={pro_id:pid,gov:f.g.value,date:f.d.value,details:f.x.value.trim(),client_contact:latin(f.k.value.trim()),client_instagram:ig(f.i.value)||null};
if(s){o.client_id=U.id;o.project=p.c;o.fee=s.price;o.package_id=s.id}
busy(f,true);
sb.from(s?'bookings':'quotes').insert(o).select('details').single().then(function(r){busy(f,false);if(r.error){toast(em(r,'تعذر الإرسال، راجع الحقول وحاول مرة أخرى'));return}MYB=null;location.hash='#/bookings';toast(hid(r.data.details)?HIDMSG:s?'وصل حجزك. ننتظر موافقة المحترف، ثم تدفع العربون.':'وصل طلبك. سيظهر السعر في صفحة حجوزاتي.')});return false}

/* ---- edit a booking or a price request before the deposit is paid ---- */
var EDB=null;
function editB(id,kind){
if(!U)return '<div class="fm card"><h2>تعديل الطلب</h2><p class="mu">سجّل الدخول أولاً.</p><a class="btn" href="#/login">دخول</a></div>';
if(!EDB||EDB.id!=id){EDB={id:id,kind:kind,row:null};
sb.from(kind=='q'?'quotes':'bookings').select('gov,date,details,client_contact,client_instagram,status,pro_response,pro_id').eq('id',id).maybeSingle().then(function(r){EDB.row=r.data||false;if(/^#\/editbook/.test(location.hash))route()})}
if(EDB.row===null)return '<div class="fm card"><p class="mu">جاري التحميل...</p></div>';
var x=EDB.row,ok=x&&(kind=='q'?x.status=='requested':x.status=='pending'&&x.pro_response!='declined');
if(!ok)return '<div class="fm card"><h2>تعديل الطلب</h2><p class="mu">لا يمكن تعديل هذا الطلب الآن.</p><div class="tb"><a class="btn" href="#/bookings">حجوزاتي</a></div></div>';
var p=proBy(x.pro_id);setTimeout(fillEB,0);
return '<div class="fm card"><h2>تعديل الطلب</h2><p class="mu"><b data-nt>'+(p?esc(p.n):'')+'</b></p><p class="mu">'+(kind=='q'?'غيّر ما تحتاجه قبل أن يُحدَّد السعر.':'غيّر ما تحتاجه قبل دفع العربون. السعر والمحترف لا يتغيران.')+'</p>'
+(kind=='b'&&x.pro_response=='accepted'?'<p class="mu">وافق المحترف على موعدك. إذا غيّرت التاريخ أو المحافظة يحتاج أن يوافق من جديد، وبقية التعديلات لا تؤثر على موافقته.</p>':'')
+'<form id="ebf" onsubmit="return saveEdit(this,\''+id+'\',\''+kind+'\')"><label>المحافظة</label><select name="g" required>'+opts(GOV)+'</select><label>تاريخ المشروع</label><input name="d" type="date" min="'+today()+'" required><label>رقم الواتساب</label><input name="k" maxlength="30" inputmode="tel" dir="ltr" placeholder="07XXXXXXXXX" required><label>اسم المستخدم في إنستغرام (اختياري، يظهر للمحترف بعد دفع العربون)</label><input name="i" maxlength="60" dir="ltr" placeholder="username"><label>تفاصيل المشروع</label><textarea name="x" minlength="10" maxlength="1500" required></textarea><p class="mu" style="font-size:12px">لا تكتب أرقاماً أو حسابات تواصل هنا، تُخفى تلقائياً.</p><div class="tb"><button class="btn">احفظ التعديل</button><a class="btn o" href="#/bookings">رجوع</a></div></form></div>'}
function fillEB(){var f=document.getElementById('ebf');if(!f||!EDB||!EDB.row)return;var x=EDB.row;f.g.value=x.gov||'';f.d.value=x.date||'';f.k.value=x.client_contact||'';f.i.value=x.client_instagram||'';f.x.value=x.details||''}
function saveEdit(f,id,kind){var x=EDB&&EDB.row;if(!x)return false;
if(!f.d.value||f.d.value<today()){toast('اختر تاريخاً صحيحاً');return false}
if(!okPhone(f.k.value)){toast('رقم الهاتف غير صحيح');return false}
if(f.x.value.trim().length<10){toast('اكتب تفاصيل المشروع');return false}
if(f.i.value.trim()&&!ig(f.i.value)){toast('اسم مستخدم إنستغرام غير صالح');return false}
var moved=f.g.value!=x.gov||f.d.value!=x.date,q=kind=='q',a={p_gov:f.g.value,p_date:f.d.value,p_details:f.x.value.trim(),p_contact:latin(f.k.value.trim()),p_ig:ig(f.i.value)||''};
a[q?'p_quote':'p_booking']=id;
busy(f,true);
/* a payment link opened for the old date must be cancelled first */
(!q&&moved&&wOn()?wCall('cancel',id):Promise.resolve({})).then(function(d){
if(d.paid){busy(f,false);toast('وصل دفع العربون لهذا الحجز، راسل الدعم.');return}
if(d.error){busy(f,false);toast('تعذر إلغاء رابط الدفع القديم، حاول مرة أخرى.');return}
return sb.rpc(q?'edit_my_quote':'edit_my_booking',a).then(function(r){busy(f,false);
if(r.error){toast(em(r,'تعذر حفظ التعديل، حاول مرة أخرى'));return}
var again=!q&&moved&&x.pro_response=='accepted';EDB=null;MYB=null;location.hash='#/bookings';
toast(again?'تم حفظ التعديل. سنسأل المحترف عن الموعد الجديد.':'تم حفظ التعديل.')})});return false}

/* ---- price offers inside "my bookings" ---- */
function quotesHtml(){var l=MYQ.filter(function(q){return q.status!='accepted'});if(!l.length)return '';
return '<h2 style="margin-top:36px">طلبات عروض الأسعار</h2><div class="grid">'+l.map(function(q){var p=proBy(q.pro_id),x;
if(q.status=='quoted')x='<div class="ok">وصلك عرض السعر.</div><div><span>السعر:</span> <b data-nt dir="ltr">'+num(q.price)+'</b> <span>دينار</span></div><div><span>العربون:</span> <b data-nt dir="ltr">'+num(Math.round(q.price*DEP/100))+'</b> <span>دينار</span></div>'+(q.admin_note?'<p data-nt>'+esc(q.admin_note)+'</p>':'')+'<div class="tb"><button type="button" class="btn" onclick="acceptQ(\''+q.id+'\',this)">أوافق وأحجز</button><button type="button" class="btn o" onclick="dropQ(\''+q.id+'\')">أرفض العرض</button></div>';
else x='<div class="mu">'+(q.status=='declined'?'تعذرت تلبية هذا الطلب.':'بانتظار تحديد السعر من فريق CREVA.')+'</div>'+(q.status=='declined'&&q.admin_note?'<p data-nt>'+esc(q.admin_note)+'</p>':'')+'<div class="tb">'+(q.status=='requested'?'<a class="btn o" href="#/editbook/'+q.id+'/q" onclick="EDB=null">تعديل الطلب</a>':'')+'<button type="button" class="btn o" onclick="dropQ(\''+q.id+'\')">حذف الطلب</button></div>';
return '<div class="card"><b data-nt>'+(p?p.n:'')+'</b><div class="mu"><span>'+esc(q.gov)+'</span> - <span data-nt>'+esc(q.date)+'</span></div><p data-nt>'+esc(q.details)+'</p>'+x+'</div>'}).join('')+'</div>'}
function acceptQ(id,b){var q=MYQ.filter(function(x){return x.id==id})[0];if(!q)return;var p=proBy(q.pro_id);b.disabled=true;
sb.from('bookings').insert({client_id:U.id,pro_id:q.pro_id,project:p?p.c:'طلب خاص',gov:q.gov,fee:q.price,client_contact:q.client_contact,quote_id:q.id}).then(function(r){if(r.error){b.disabled=false;toast(em(r,'تعذر إتمام الحجز'));return}MYB=null;route();toast('وصل حجزك. ننتظر موافقة المحترف، ثم تدفع العربون.')})}
function dropQ(id){ask('حذف الطلب','هل أنت متأكد؟ لا يمكن التراجع.','نعم، احذف',function(){sb.from('quotes').delete().eq('id',id).then(function(r){MYB=null;r.error?toast('تعذر الحذف'):route()})})}

/* ---- job opportunities and events ---- */
function tabs(on){return '<div class="chips"><a class="chip'+(on=='j'?' on':'')+'" href="#/jobs">فرص العمل</a><a class="chip'+(on=='e'?' on':'')+'" href="#/events">الفعاليات</a></div>'}
function loadJobs(){Promise.all([sb.from('jobs').select('*').order('created_at',{ascending:false}),U?sb.from('applications').select('job_id').eq('user_id',U.id):Promise.resolve({data:[]})]).then(function(r){if(r[0].error)toast('تعذر تحميل الفرص');JOBS=r[0].data||[];APPS=(r[1].data||[]).map(function(a){return a.job_id});if(/^#\/jobs/.test(location.hash))route()})}
function jobs(){if(!sb)return '';if(JOBS===null){loadJobs();return '<div class="fm card"><p class="mu">جاري التحميل...</p></div>'}
var open=JOBS.filter(function(j){return j.status=='approved'}),my=U?JOBS.filter(function(j){return j.user_id==U.id}):[],ST={pending:'بانتظار المراجعة',approved:'منشورة',closed:'مغلقة'};
var list=open.length?open.map(function(j){var a;
if(!U)a='<a class="btn o" href="#/login">سجّل الدخول للتقديم</a>';
else if(j.user_id==U.id)a='<div class="mu">هذه فرصتك</div>';
else if(APPS.indexOf(j.id)>=0)a='<div class="ok">قدّمت على هذه الفرصة</div>';
else a='<details class="rpt"><summary>قدّم الآن</summary><form onsubmit="return applyJob(this,\''+j.id+'\')"><label>عرّف بنفسك وخبرتك</label><textarea name="m" minlength="10" maxlength="1000" required></textarea><label>رقم الواتساب (يراه فريق CREVA فقط)</label><input name="k" maxlength="30" inputmode="tel" dir="ltr" placeholder="07XXXXXXXXX" required><div class="tb"><button class="btn">أرسل التقديم</button></div></form></details>';
return '<div class="card"><b data-nt>'+esc(j.title)+'</b><div class="mu" data-nt>'+esc(j.company)+'</div><div class="mu">'+esc([j.category,j.gov].filter(Boolean).join(' - '))+'</div><p data-nt class="pre">'+esc(j.description)+'</p>'+a+'</div>'}).join(''):'<div class="card mu">لا توجد فرص منشورة بعد.</div>';
var post=U?'<div class="fm card" style="margin-top:30px"><h2>انشر فرصة عمل</h2><p class="mu">تظهر بعد مراجعة الإدارة. لا تكتب أرقاماً أو حسابات تواصل، التقديم يصل عبر CREVA.</p><form onsubmit="return saveJob(this)"><label>اسم الشركة أو الفريق</label><input name="c" minlength="2" maxlength="80" required><label>عنوان الفرصة</label><input name="t" minlength="5" maxlength="100" required><label>التخصص</label><select name="s">'+opts(CATS)+'</select><label>المحافظة</label><select name="g">'+opts(GOV)+'</select><label>وصف الفرصة</label><textarea name="d" minlength="20" maxlength="2000" required></textarea><div class="tb"><button class="btn">أرسل للمراجعة</button></div></form></div>':'<p class="mu" style="margin-top:20px"><a class="btn o" href="#/login">سجّل الدخول لنشر فرصة</a></p>';
var mineHtml=my.length?'<h2 style="margin-top:30px">فرصي</h2><div class="grid">'+my.map(function(j){return '<div class="card"><b data-nt>'+esc(j.title)+'</b><div class="mu">'+ST[j.status]+'</div><div class="tb"><button type="button" class="btn o" onclick="delJob(\''+j.id+'\')">حذف</button></div></div>'}).join('')+'</div>':'';
return '<section style="margin-top:36px">'+tabs('j')+'<h2>فرص العمل</h2><p class="mu">فرص تنشرها الشركات والفرق الإعلامية. تقديمك يصل إلى فريق CREVA وهو يوصلك بصاحب الفرصة.</p><div class="grid">'+list+'</div>'+mineHtml+post+'</section>'}
function applyJob(f,id){if(!okPhone(f.k.value)){toast('رقم الهاتف غير صحيح');return false}busy(f,true);
sb.from('applications').insert({job_id:id,message:f.m.value.trim(),contact:latin(f.k.value.trim())}).then(function(r){busy(f,false);if(r.error){toast(em(r,'تعذر إرسال التقديم'));return}APPS.push(id);route();toast('وصل تقديمك. سيتواصل معك فريق CREVA.')});return false}
function saveJob(f){busy(f,true);
sb.from('jobs').insert({company:f.c.value.trim(),title:f.t.value.trim(),category:f.s.value,gov:f.g.value,description:f.d.value.trim()}).select('description').single().then(function(r){busy(f,false);if(r.error){toast(em(r,'تعذر الحفظ، راجع الحقول'));return}JOBS=null;route();toast(hid(r.data.description)?HIDMSG:'وصلت فرصتك، وتظهر بعد مراجعة الإدارة.')});return false}
function delJob(id){ask('حذف الفرصة','هل أنت متأكد من حذف هذه الفرصة وكل التقديمات عليها؟','نعم، احذف',function(){sb.from('jobs').delete().eq('id',id).then(function(r){JOBS=null;r.error?toast('تعذر الحذف'):route()})})}
function loadEvents(){sb.from('events').select('*').order('starts_at').then(function(r){EVS=r.data||[];if(/^#\/events/.test(location.hash))route()})}
function events(){if(!sb)return '';if(EVS===null){loadEvents();return '<div class="fm card"><p class="mu">جاري التحميل...</p></div>'}
var l=EVS.filter(function(e){return e.starts_at>=today()});
return '<section style="margin-top:36px">'+tabs('e')+'<h2>الفعاليات</h2><p class="mu">لقاءات وورش وأنشطة للعاملين في المجال الإعلامي.</p><div class="grid">'+(l.length?l.map(function(e){return '<div class="card"><b data-nt>'+esc(e.title)+'</b><div class="mu">'+esc(e.starts_at)+(e.gov?' - <span>'+esc(e.gov)+'</span>':'')+'</div><div class="mu" data-nt>'+esc(e.place||'')+'</div><p data-nt class="pre">'+esc(e.description||'')+'</p></div>'}).join(''):'<div class="card mu">لا توجد فعاليات معلنة بعد.</div>')+'</div></section>'}
