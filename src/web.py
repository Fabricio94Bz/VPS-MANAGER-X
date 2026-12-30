from flask import Flask,request,abort,jsonify,send_file
import secrets,time,subprocess,json,collections
from werkzeug.security import check_password_hash
app=Flask(__name__)
app.config['MAX_CONTENT_LENGTH']=2048
sessions={}
fails=collections.defaultdict(list)
host='__DOMAIN__'
@app.after_request
def headers(r):
 r.headers['Cache-Control']='no-store'
 r.headers['Content-Security-Policy']="default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
 r.headers['X-Content-Type-Options']='nosniff'
 r.headers['Referrer-Policy']='no-referrer'
 return r
@app.get('/')
def home():return send_file('index.html')
@app.get('/x.js')
def js():return send_file('x.js')
@app.post('/api')
def api():
 if request.host!=host or request.headers.get('Origin')!='https://'+host or not request.is_json:abort(403)
 d=request.get_json()
 if not isinstance(d,dict):abort(400)
 op=d.get('op')
 now=time.monotonic()
 token=request.cookies.get('__Host-vx','')
 for k in list(sessions):
  if sessions[k]<now:sessions.pop(k)
 if op=='login':
  ip=request.headers.get('X-Real-IP','')
  fails[ip]=[x for x in fails[ip] if now-x<600]
  if len(fails[ip])>=6:return jsonify(error='Aguarde 10 minutos para tentar de novo.'),429
  if not check_password_hash(open('/etc/vpsmx-web.hash').read().strip(),str(d.get('pass',''))):
   fails[ip].append(now)
   return jsonify(error='Senha incorreta.'),401
  fails.pop(ip,None)
  sessions.pop(token,None)
  token=secrets.token_urlsafe(32)
  sessions[token]=now+3600
  r=jsonify(ok=True)
  r.set_cookie('__Host-vx',token,secure=True,httponly=True,samesite='Strict',max_age=3600)
  return r
 if token not in sessions:return jsonify(error='Entre para continuar.'),401
 if op=='logout':
  sessions.pop(token,None)
  r=jsonify(ok=True);r.delete_cookie('__Host-vx',secure=True,httponly=True,samesite='Strict');return r
 try:
  return jsonify(json.loads(subprocess.check_output(['sudo','-n','/usr/local/sbin/vx-action'],input=json.dumps(d),text=True,timeout=23)))
 except (ValueError,subprocess.SubprocessError):return jsonify(error='Confira se a conta existe, está liberada e se os dados são válidos. Atualize a lista antes de repetir.'),409
