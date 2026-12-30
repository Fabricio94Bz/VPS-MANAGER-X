"""Run with python3 tests/telegram.py on Ubuntu. No real tokens or accounts."""
from pathlib import Path
from unittest.mock import Mock,patch
import runpy,sys,io,time
src=Path(__file__).resolve().parent
manager=src/'manager' if (src/'manager').exists() else src.parent/'src/manager'
ns=runpy.run_path(str(manager))
reply=ns['tg_reply']
g=reply.__globals__
msg=dict(chat=dict(type='private',id=123),text='/teste',date=int(time.time()))
msg['from']={'id':123}
fake=Mock(return_value='TEST_LOGIN')
with patch.dict(g,run=fake):
 assert reply('teste',999,msg) is None
 assert reply('teste',123,dict(msg,chat=dict(type='group',id=123))) is None
 assert reply('teste',123,dict(msg,**{'from':{'id':777}})) is None
 assert '15 minutos' in reply('teste',123,dict(msg,text='/teste extra'))
 fake.assert_not_called()
 assert reply('teste',123,msg)=='TEST_LOGIN'
 fake.assert_called_once_with('sudo','-n','/usr/local/sbin/menu','telegram-test')
 fake.return_value='{"ram":1,"disco":3,"contas":[["vx_demo","Ativo","",1]]}'
 assert '1 online' in reply('status',123,dict(msg,text='/status'))
 assert 'vx_demo' in reply('status',123,dict(msg,text='/online'))
print('Telegram OK - simulated requests')
