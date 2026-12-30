# VPS Manager X

Painel web em português e menu de terminal para administrar contas de encaminhamento SSH no Ubuntu Server 24.04 LTS. O GitHub distribui o código. A aplicação, as contas e os dados ficam na sua VPS.

## Instalação completa no Ubuntu 24.04 LTS

Leia os requisitos abaixo antes de começar. Para instalar o painel e os três transportes do [guia do SecondVPN](GUIA.md), execute em uma VPS limpa:

~~~bash
curl -fsSL https://raw.githubusercontent.com/Fabricio94Bz/VPS-MANAGER-X/main/install.sh | sudo bash -s -- --completo
~~~

O modo completo aguarda até três minutos pelo certificado do Caddy. Se o tempo acabar, corrija o DNS ou o firewall e repita o comando. A senha inicial aparece na primeira instalação. As portas TCP 8080, 8443 e 9443 devem estar livres. Libere no provedor apenas os modos que pretende usar. Mantenha 2222 e 8963 locais. Em uma instalação compatível, o comando acrescenta a extensão se estiver ausente e preserva a senha. Ele não atualiza o código de uma extensão já instalada.

## Instalação básica em uma VPS limpa

Use uma máquina com IPv4 público, systemd, OpenSSH com PAM na porta 22, curl, sudo e repositório Ubuntu Universe habilitado. Libere TCP 80 e 443 no firewall local e no provedor. Preserve o acesso administrativo à porta 22. Mantenha uma sessão SSH e o console do provedor disponíveis durante a instalação.

O instalador tem privilégios de administrador e altera SSH, PAM, sudoers, regras de saída e serviços. Leia [install.sh](install.sh) antes de executar. Faça um snapshot antes da primeira instalação. Para usar uma revisão fixa, substitua main pelo SHA do commit revisado.

```bash
curl -fsSL https://raw.githubusercontent.com/Fabricio94Bz/VPS-MANAGER-X/main/install.sh | sudo bash
```

No fim da primeira instalação, procure **ACESSO AO PAINEL WEB**. O link e a senha inicial aparecem em linhas separadas. Guarde a senha antes de fechar o terminal e evite compartilhar a saída. Ao executar novamente, o instalador mostra o link e mantém a senha atual sem exibi-la.

O domínio padrão é painel.IP-COM-HIFENS.sslip.io. O Caddy solicita HTTPS automaticamente. O IP é consultado em checkip.amazonaws.com. Para dispensar essa consulta e usar seu próprio domínio, aponte o registro A para a VPS e defina ambos os valores, substituindo os exemplos.

```bash
curl -fsSL https://raw.githubusercontent.com/Fabricio94Bz/VPS-MANAGER-X/main/install.sh | sudo VPS_IP=203.0.113.10 VPS_DOMAIN=painel.exemplo.com bash
```

O IPv4 de exemplo é reservado e precisa ser trocado. As portas 80, 443 e 8963 devem estar livres. O instalador recusa conflitos com outro painel ou proxy e não migra instalações antigas. A porta 8963 permanece local. Não exponha essa porta.

## Menu interativo

Execute `sudo menu`. Use 01 a 09 para administrar contas, 10 para consultar modos, 11 a 19 para ferramentas, 20 para atualizar a tela e 00 para sair. O limite conta sessões SSH simultâneas. O monitor mostra uma consulta instantânea. O tráfego mostra a taxa por interface durante um segundo. O CSV fica em `/var/lib/vpsmx` com acesso restrito e sem senhas.

Para atualizar apenas o comando de terminal em uma instalação do VPS Manager X com painel e limites, saia do menu atual e execute

~~~bash
curl -fsSL https://raw.githubusercontent.com/Fabricio94Bz/VPS-MANAGER-X/main/install.sh | sudo bash -s -- --atualizar-menu
~~~

A versão anterior fica em `/opt/vpsmx/menu.anterior`. Para restaurar, execute `sudo install -m755 /opt/vpsmx/menu.anterior /usr/local/sbin/menu`. A atualização preserva o painel, os serviços e as contas.

## Operação

- Use **Criar conta** ou **Teste por minutos**. Os nomes começam com `vx_`. Guarde o login gerado antes de fechar o diálogo.
- Testes duram de 1 a 1440 minutos desde a criação. Renovar converte o teste em dias. Validades diárias vencem à meia-noite UTC.
- O limite conta sessões SSH concorrentes, de 1 a 100. Zero deixa a conta sem limite. Reduzir o limite encerra conexões excedentes. Não há identificação física de aparelhos.
- Use `sudo menu` para administrar pelo terminal ou `sudo menu status` para consultar JSON. O painel web dá acesso a funções administrativas. Use senha exclusiva e mantenha o sistema atualizado.
- O perfil SSH de um aplicativo pode estar vinculado ao endereço e às chaves de outro servidor. Este projeto não instala nem reconfigura aplicativos Android.

## Diagnóstico

```bash
sudo systemctl status vpsmx-web vx-guard vpsmx-firewall caddy
sudo journalctl -u vpsmx-web -u vx-guard -u caddy -n 60 --no-pager
sudo sshd -t
```

Se o HTTPS não abrir, confira DNS, regras de entrada e logs do Caddy. As cópias de SSH e PAM ficam em /opt/vpsmx. Não exclua vx-guard com a regra PAM ativa. Para desfazer uma instalação completa, restaure o snapshot da VPS.

Para redefinir a senha do painel, execute no terminal da VPS e guarde a nova senha. Reiniciar o serviço encerra as sessões web.

```bash
sudo python3 -I -c 'import secrets;from werkzeug.security import generate_password_hash as h;p=secrets.token_urlsafe(24);open("/etc/vpsmx-web.hash","w").write(h(p));print(p)' && sudo systemctl restart vpsmx-web
```

## Desenvolvimento

Edite os arquivos em src e execute `python3 build.py` para regenerar o instalador autônomo. Em Ubuntu 24.04 com Python 3, `bash install.sh --check` valida os arquivos incorporados sem instalar serviços. Esse teste não simula uma instalação completa.
Em imagens Oracle com as regras padrão de bloqueio do iptables e Oracle Cloud Agent, a instalação também permite TCP 80 e 443 no IPv4 local. Repetir o comando verifica essa regra nas instalações identificadas por /etc/vpsmx-domain. As regras de entrada da VCN continuam sob controle do provedor.
