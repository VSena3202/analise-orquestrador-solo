from urllib.parse import urlencode
T='2026-01-05T08:00'
def t(hm):return T[:11]+hm
def eq(a,b):
 assert a==b,(a,b)
def api(p,b=None,status=None,key=None):
 code,out,ct=rpc('send',[p,b,key])
 assert code==(status or (200 if b is None else 201)),(p,code,out,status)
 return out
def err(p,b,msg,status=409,key=None):
 eq(api(p,b,status,key),dict(error=msg))
def prod(sku='A',made=False,cost=50):
 return dict(sku=sku,name='Peça',type='made' if made else 'raw')|({} if made else dict(unit_cost=cost))
def item(sku='A',made=False,cost=50):return api('products',prod(sku,made,cost))['id']
def bom(p,*items):
 return api(f'products/{p}/bom',dict(items=[dict(component_id=k,quantity=n) for k,n in items]))
def receive(p,n=10,name='R',at=T,**kw):
 return api('stock/receipts',dict(product_id=p,lot=name,at=at,quantity=n,**kw))['lot_id']
def stock(p):return api(f'stock/{p}')
def shifts(*rows):return [dict(weekday=d,start=a,end=z) for d,a,z in rows]
def machine(rate=60,calendar=None):
 return api('machines',dict(name='M',hourly_rate=rate,shifts=calendar if calendar is not None else shifts((0,'08:00','09:00'))))['id']
def route(p,*machines,mpu=10,setup=0):
 return api(f'products/{p}/routing',dict(steps=[dict(machine_id=k,setup_minutes=setup,minutes_per_unit=mpu) for k in machines]))
def order_data(p,n=2,priority=2,due=t('09:00')):return dict(product_id=p,quantity=n,due=due,priority=priority)
def order(p,*args):return api('orders',order_data(p,*args))['id']
def get(o):return api(f'orders/{o}')
def action(o,verb='release'):return api(f'orders/{o}/{verb}',{},200)
def base(n=2,steps=1,qty=10,rate=60,calendar=None,sku='B',mpu=10):
 a=item()
 p=item(sku,True)
 bom(p,(a,1))
 m=machine(rate,calendar)
 route(p,*([m]*steps),mpu=mpu)
 if qty:receive(a,qty)
 return a,p,m,order(p,n)
def ready(*args,**kw):
 a,p,m,o=base(*args,**kw)
 action(o)
 return o
def start(o,n=1,hm='08:00',rw=False):
 return api(f'orders/{o}/steps/{n}/start',dict(operator='Ana',at=t(hm),rework=rw))['id']
def sess(x,verb,**kw):return api(f'sessions/{x}/{verb}',kw,200)
def finish(x,g=2,s=0,hm='08:10'):return sess(x,'finish',at=t(hm),good=g,scrap=s)
def serial(o,j=1):return f'OP-{o}-{j:04}'
def inspect(o,j=1,result='approved'):
 return api(f'serials/{serial(o,j)}/inspections',dict(result=result,at=t('10:00'),inspector='I'))
def done(n=2):
 a,p,m,o=base(n)
 action(o)
 finish(start(o),n)
 return a,p,o,stock(p)['lots'][0]['lot_id']
def schedule(ids,at=T):return api('schedule',{'order_ids':ids,'from':at},200)
def kpis(m,a,z):return api(f'machines/{m}/kpis?'+urlencode({'from':t(a),'to':t(z)}))
def cost(o):return api(f'orders/{o}/cost')
def csv(rows,status=201):return api('import/products',rows,status)
head='sku;name;type;unit_cost'
cases={}
def test(fn):
 cases[fn.__name__]=fn
 return fn

@test
def G1(): # G3, G4: trim obrigatório e inteiros estritos
 eq(api('products',prod(' x '))['sku'],'x')
 for x in (True,1.2,'3',-1):err('products',prod('y',cost=x),'INVALID',422)
 err('products',prod('  '),'INVALID',422)
@test
def G2(): # G2: id de URL inexistente antes de corpo inválido, id de corpo inválido
 err('products/912345/bom',{'items':[]},'NOT_FOUND',404)
 err('stock/receipts',dict(product_id=345,lot='a',at=T,quantity=1),'INVALID',422)
@test
def G3(): # G8: chave simultânea, persistência após restart, conflito de rota e corpo
 req=['products',prod(),'once']
 results=rpc('many',[req]*6)
 for r in results:eq(r[:2],results[0][:2])
 eq(results[0][0],201)
 rpc('boot','G3')
 eq(api(*req[:2],key='once'),results[0][1])
 eq(len(api('products')),1)
 err('products',prod('Y'),'IDEMPOTENCY_CONFLICT',key='once')
 err('machines',dict(name='M',hourly_rate=1,shifts=[]),'IDEMPOTENCY_CONFLICT',key='once')
@test
def G4(): # G7 e M3: falta do segundo material desfaz toda reserva
 a,p,m,o=base(qty=3)
 c=item('c')
 bom(p,(a,1),(c,1))
 o=order(p)
 err(f'orders/{o}/release',{},'INSUFFICIENT_STOCK')
 eq(stock(a)['available'],3)
 eq(get(o)['reservations'],[])
@test
def G5(): # G8: só 2xx são memorizadas
 item()
 err('products',prod(),'DUPLICATE_SKU',key='new')
 eq(api('products',prod('B'),key='new')['sku'],'B')
@test
def M1_1(): # M1: SKU único sem diferenciar caixa e listagem por id
 a=item('x')
 err('products',prod('X'),'DUPLICATE_SKU')
 b=item('Y',True)
 eq([r['id'] for r in api('products')],[a,b])
 eq(api(f'products/{b}')['type'],'made')
@test
def M1_2(): # M1: versões imutáveis e mais recente por padrão
 a,b=item(),item('b',True)
 v=bom(b,(a,1))
 eq(v['version'],1)
 w=bom(b,(a,2))
 eq(w['version'],2)
 eq(api(f'products/{b}/bom?version=1'),v)
 eq(api(f'products/{b}/bom'),w)
@test
def M1_3(): # M1: ciclo indireto com versões atuais
 a,b,c=[item(k,True) for k in 'abc']
 bom(a,(b,1));bom(b,(c,1))
 err(f'products/{c}/bom',dict(items=[dict(component_id=a,quantity=1)]),'BOM_CYCLE')
 err(f'products/{c}/bom',None,'NOT_FOUND',404)
@test
def M1_4(): # M1: soma do raw compartilhado entre níveis
 a,b,c,d=item(),item('b'),item('c',True),item('d',True)
 bom(c,(a,3),(b,1));bom(d,(c,2),(a,4))
 eq(api(f'products/{d}/explosion?quantity=3'),dict(materials=[dict(product_id=a,quantity=30),dict(product_id=b,quantity=6)]))
@test
def M1_5(): # M1: made sem estrutura em nível interno, componente repetido
 p,c=item('p',True),item('c',True)
 bom(p,(c,1))
 err(f'products/{p}/explosion?quantity=2',None,'BOM_MISSING')
 err(f'products/{p}/bom',dict(items=[dict(component_id=c,quantity=1)]*2),'INVALID',422)
@test
def M2_1(): # M2: custo padrão, ajuste e lote duplicado
 a=item()
 k=receive(a)
 eq(stock(a)['lots'][0]['unit_cost'],50)
 eq(api('stock/adjustments',dict(lot_id=k,delta=-3,reason='X'))['on_hand'],7)
 err('stock/receipts',dict(product_id=a,at=T,lot='R',quantity=1),'DUPLICATE_LOT')
@test
def M2_2(): # M2: bloquear duas vezes e excluir bloqueado da disponibilidade
 a=item();k=receive(a)
 for verb in ['block','block','unblock']:
  api(f'lots/{k}/{verb}',{},200)
  eq(stock(a)['available'],10 if verb=='unblock' else 0)
@test
def M2_3(): # M2 e M3: FIFO por entrada e depois id, inclusive saldo zero
 a,p,m,o=base(3,qty=0)
 late=receive(a,4,'late',t('09:00'))
 early=receive(a,1,'early');second=receive(a,3,'second')
 eq([(r['lot_id'],r['quantity']) for r in action(o)['reservations']],[(early,1),(second,2)])
 start(o)
 eq([(l['lot_id'],l['on_hand']) for l in stock(a)['lots']],[(early,0),(second,1),(late,4)])
@test
def M2_4(): # M2: bloqueio e ajuste abaixo da reserva
 a,p,m,o=base();action(o)
 k=stock(a)['lots'][0]['lot_id']
 err(f'lots/{k}/block',{},'LOT_RESERVED')
 err('stock/adjustments',dict(lot_id=k,delta=-9,reason='bad'),'INSUFFICIENT_STOCK')
 eq(stock(a)['on_hand'],10)
@test
def M2_5(): # M2: lote produzido com serial pendente não pode ser desbloqueado
 a,p,o,k=done()
 inspect(o)
 err(f'lots/{k}/unblock',{},'QUALITY_PENDING')
 eq(stock(p)['available'],0)
@test
def M3_1(): # M3: cancelamento libera reservas e não repete
 a,p,m,o=base()
 eq(action(o)['status'],'released')
 eq(action(o,'cancel')['status'],'cancelled')
 eq(stock(a)['reserved'],0)
 err(f'orders/{o}/cancel',{},'INVALID_STATE')
@test
def M3_2(): # M3: ausência de estrutura ou roteiro, ou ambos
 p=item('P',True)
 r=api('orders',order_data(p),409)
 choices['missing']=r
 assert r in [{'error':'BOM_MISSING'},{'error':'ROUTING_MISSING'}],r
 bom(p,(item(),1))
 err('orders',order_data(p),'ROUTING_MISSING')
 c=item('C',True);route(c,machine())
 err('orders',order_data(c),'BOM_MISSING')
@test
def M3_3(): # M3 e G9: liberações simultâneas competem pela última unidade
 a,p,m,o=base(1,qty=1)
 ids=[o,order(p,1)]
 r=rpc('many',[[f'orders/{j}/release',{},None] for j in ids])
 eq(sorted(x[0] for x in r),[200,409])
 eq(next(x[1] for x in r if x[0]==409),dict(error='INSUFFICIENT_STOCK'))
 eq(stock(a)['reserved'],1)
@test
def M3_4(): # M3: versões de estrutura e roteiro congeladas
 a,p,m,o=base()
 bom(p,(a,4));route(p,m,mpu=33)
 r=action(o)
 eq((r['bom_version'],r['routing_version'],r['steps'][0]['minutes_per_unit'],r['reservations'][0]['quantity']),(1,1,10,2))
@test
def M3_5(): # M3: sobreposição domingo/segunda e turnos encostados
 for z in ['01:00','02:00']:
  b=dict(name='M',hourly_rate=0,shifts=shifts((6,'22:00','02:00'),(0,z,'04:00')))
  if z=='01:00':err('machines',b,'INVALID',422)
  else:api('machines',b)
@test
def M4_1(): # M4: início consome reserva uma vez, produção parcial
 a,p,m,o=base();action(o)
 finish(start(o),1)
 eq(get(o)['status'],'in_progress')
 finish(start(o,hm='08:11'),1,0,'08:20')
 eq(get(o)['status'],'done')
 eq((stock(a)['reserved'],stock(a)['on_hand']),(0,8))
@test
def M4_2(): # M4: estorno preserva dados e retira quantidades
 o=ready();x=start(o);finish(x,1)
 r=sess(x,'reverse',reason='X')
 eq((r['status'],r['good'],r['worked_minutes']),('reversed',1,10))
 eq(get(o)['good'],0)
@test
def M4_3(): # M4: estorno bloqueado com próxima aberta e depois com produção
 o=ready(steps=2);x=start(o);finish(x)
 y=start(o,2,'08:11')
 for _ in range(2):
  err(f'sessions/{x}/reverse',dict(reason='X'),'REVERSAL_BLOCKED')
  if not _:finish(y,1,0,'08:20')
@test
def M4_4(): # M4: zero peças boas conclui etapas seguintes sem sessão
 o=ready(steps=3);finish(start(o),0,2)
 r=get(o)
 eq([st['status'] for st in r['steps']],['done']*3)
 eq((r['status'],r['scrap'],r['good']),('done',2,0))
 eq(cost(o)['unit_cost'],None)
@test
def M4_5(): # M4: ocupação em pausa, operador normalizado, fim pausado
 o=ready();x=start(o)
 sess(x,'pause',at=t('08:03'),reason='x')
 for name,msg in [(' ana ','OPERATOR_BUSY'),('B','MACHINE_BUSY')]:
  err(f'orders/{o}/steps/1/start',dict(operator=name,at=t('08:05')),msg)
 sess(x,'resume',at=t('08:09'))
 sess(x,'pause',at=t('08:11'),reason='x')
 eq(finish(x,hm='08:30')['worked_minutes'],5)
@test
def M5_1(): # M5: duração com setup, simulação sem efeito
 a,p,m,o=base()
 route(p,m,setup=3,mpu=2);j=order(p,4)
 eq(schedule([j]),dict(operations=[dict(order_id=j,seq=1,machine_id=m,start=T,end=t('08:11'),segments=[dict(start=T,end=t('08:11'))])],late=[]))
 eq(get(j)['status'],'draft')
@test
def M5_2(): # M5: sem capacidade e lista com repetição
 a,p,m,o=base(calendar=[])
 err('schedule',{'from':T,'order_ids':[o]},'NO_CAPACITY')
 err('schedule',{'from':T,'order_ids':[o,o]},'INVALID',422)
@test
def M5_3(): # M5: turno noturno inclusive início após meia-noite
 a,p,m,o=base(calendar=shifts((0,'23:00','02:00')))
 eq(schedule([o],t('23:50'))['operations'][0]['end'],'2026-01-06T00:10')
 eq(schedule([o],'2026-01-06T00:10')['operations'][0]['end'],'2026-01-06T00:30')
@test
def M5_4(): # M5: turnos adjacentes unidos, lacuna e atraso corrido
 a,p,m,o=base(calendar=shifts((0,'08:00','08:05'),(0,'08:05','08:12'),(0,'10:00','11:00')))
 r=schedule([o])
 eq(r['operations'][0]['segments'],[dict(start=T,end=t('08:12')),dict(start=t('10:00'),end=t('10:08'))])
 eq(r['late'],[dict(order_id=o,minutes_late=68)])
@test
def M5_5(): # M5: ordem por prioridade, prazo, id e disputa de máquina
 a,p,m,o=base(1)
 x=order(p,1,1);y=order(p,1,2,t('08:50'));z=order(p,1)
 r=schedule([z,y,o,x])
 eq([(u['order_id'],u['start']) for u in r['operations']],[(x,T),(y,t('08:10')),(o,t('08:20')),(z,t('08:30'))])
@test
def M6_1(): # M6: serial por peça, lote bloqueado até última aprovação
 a,p,o,k=done()
 eq(api('serials/'+serial(o,2))['status'],'pending')
 inspect(o);eq(stock(p)['available'],0)
 inspect(o,2);eq(stock(p)['available'],2)
@test
def M6_2(): # M6: histórico de inspeções e último resultado
 a,p,o,k=done(1)
 x=inspect(o,1,'rejected');y=inspect(o)
 r=api('serials/'+serial(o))
 eq((r['inspections'],r['status']),([x,y],'approved'))
@test
def M6_3(): # M6: rejeição após desbloqueio e nova aprovação
 a,p,o,k=done(1);inspect(o)
 inspect(o,1,'rejected')
 eq(stock(p)['available'],0)
 inspect(o);eq(stock(p)['available'],1)
@test
def M6_4(): # M6: rejeição com reserva não grava inspeção
 a,p,o,k=done(1);first=inspect(o)
 c=item('C',True);bom(c,(p,1));route(c,machine());action(order(c,1))
 err('serials/'+serial(o)+'/inspections',dict(inspector='Q',at=t('11:00'),result='rejected'),'LOT_RESERVED')
 eq(api('serials/'+serial(o))['inspections'],[first])
@test
def M6_5(): # M6: rastreio em três níveis, where-used transitivo
 a,p,o,k=done(1);inspect(o)
 raw=stock(a)['lots'][0]['lot_id']
 rows=[dict(product_id=a,lot_id=raw,lot='R',quantity=1,order_id=None,materials=[])]
 sns=[serial(o)]
 for j,name in enumerate(['C','D']):
  c=item(name,True);bom(c,(p,1));route(c,machine())
  rows=[dict(product_id=p,lot_id=k,lot=f'OP-{o}',quantity=1,order_id=o,materials=rows)]
  o=order(c,1);action(o)
  finish(start(o,hm=f'{11+j}:00'),1,0,f'{11+j}:10')
  p=c;k=stock(c)['lots'][0]['lot_id'];sns.append(serial(o))
  if not j:api(f'serials/{serial(o)}/inspections',dict(inspector='I',at=t('11:30'),result='approved'))
 eq(api('trace/'+serial(o)),dict(order_id=o,serial=serial(o),materials=rows))
 eq(api(f'lots/{raw}/where-used'),dict(serials=sns))
@test
def M7_1(): # M7: materiais pelo custo dos lotes e metade para cima
 a,p,m,o=base(qty=0,rate=6)
 receive(a,1,'L1',unit_cost=30);receive(a,1,'L2',unit_cost=31)
 err(f'orders/{o}/cost',None,'INVALID_STATE')
 action(o);finish(start(o))
 eq(cost(o),dict(material_cost=61,machine_cost=1,total_cost=62,unit_cost=31))
 eq(stock(p)['lots'][0]['unit_cost'],31)
@test
def M7_2(): # M7: divisores nulos com período sem turno nem trabalho
 m=machine()
 eq(kpis(m,'10:00','11:00'),dict(planned_minutes=0,worked_minutes=0,rework_minutes=0,good=0,scrap=0,availability=None,performance=None,quality=None,oee=None))
@test
def M7_3(): # M7: arredondar somente soma (0,5+0,5) e unitário (50,5)
 o=ready(rate=30)
 finish(start(o),1,0,'08:01');finish(start(o,hm='08:02'),1,0,'08:03')
 eq(cost(o),dict(material_cost=100,machine_cost=1,total_cost=101,unit_cost=51))
@test
def M7_4(): # M7: recorte da sessão, pausa e fim exclusivo
 a,p,m,o=base(3);action(o);x=start(o)
 sess(x,'pause',at=t('08:12'),reason='x');sess(x,'resume',at=t('08:17'))
 finish(x,2,1,'08:30')
 eq(kpis(m,'08:10','08:30'),dict(planned_minutes=20,worked_minutes=15,rework_minutes=0,good=0,scrap=0,availability=.75,performance=0,quality=None,oee=None))
 eq(kpis(m,'08:10','08:40'),dict(planned_minutes=30,worked_minutes=15,rework_minutes=0,good=2,scrap=1,availability=.5,performance=2,quality=.6667,oee=.6667))
@test
def M7_5(): # M7: rework soma custo e disponibilidade, excluído do denominador de performance
 a,p,m,o=base();action(o)
 finish(start(o),1,0,'08:05')
 finish(start(o,hm='08:05',rw=True),0,0,'08:10')
 finish(start(o,hm='08:10'),1,0,'08:15')
 eq(kpis(m,'08:00','09:00'),dict(planned_minutes=60,worked_minutes=15,rework_minutes=5,good=2,scrap=0,availability=.25,performance=2,quality=1,oee=.5))
 eq(cost(o)['machine_cost'],15)
@test
def M8_1(): # M8: reais inteiros, centavos e milhar
 eq(csv(head+'\na;x;raw;12\nb;y;raw;12,50\nc;z;raw;1.234,56\nd;w;made;'),dict(imported=4))
 eq([p.get('unit_cost') for p in api('products')],[1200,1250,123456,None])
@test
def M8_2(): # M8: relatório por status e cabeçalho mesmo vazio
 a,p,m,o=base()
 header='id;sku;quantity;status;good;scrap;due\n'
 eq(api('reports/orders.csv?status=draft'),header+f'{o};B;2;draft;0;0;{t("09:00")}\n')
 eq(api('reports/orders.csv?status=done'),header)
 err('reports/orders.csv?status=bad',None,'INVALID',422)
@test
def M8_3(): # M8: BOM, CRLF, aspas duplas e delimitador no campo
 eq(csv('\ufeff'+head+'\r\nA;"Peça; ""um""";raw;0,01\r\n'),dict(imported=1))
 eq(api('products')[0]['name'],'Peça; "um"')
@test
def M8_4(): # M8: linha física, prioridade INVALID_FIELD e atomicidade
 item('X')
 r=csv(head+'\na;a;raw;1\n\nx;a;raw;1\nb;b;raw;12.34,00\na;c;made;\nx;x;raw;2,0\nd;d;raw',422)
 eq(r,dict(error='INVALID_CSV',lines=[dict(line=n,code='DUPLICATE_SKU' if n in (4,6) else 'INVALID_FIELD') for n in [4,5,6,7,8]]))
 eq(len(api('products')),1)
@test
def M8_5(): # M8: proteção de fórmula, LF e aspas quando necessário
 a,p,m,o=base(sku='=1;2')
 expected=f'id;sku;quantity;status;good;scrap;due\n{o};"\'=1;2";2;draft;0;0;{t("09:00")}\n'
 for s in ['+a','-b','@c']:
  c=item(s,True);bom(c,(a,1));route(c,m)
  expected+=f"{order(c)};'{s};2;draft;0;0;{t('09:00')}\n"
 code,body,ct=rpc('send',['reports/orders.csv',None,None])
 eq((code,body),(200,expected))
 assert 'text/csv' in ct.lower() and 'charset=utf-8' in ct.lower().replace(' ',''),ct

def adjustment():
 a,p,o,k=done(1);inspect(o)
 choices['adjustment']=api('stock/adjustments',dict(lot_id=k,delta=1,reason='inventário'))
 choices['stock']=stock(p)
 choices['serial2']=rpc('send',['serials/'+serial(o,2),None,None])[:2]
 choices['where_used']=api("lots/"+str(stock(a)['lots'][0]['lot_id'])+"/where-used")
assert len(cases)==45
