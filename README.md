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

## UDP pelo túnel (udpgw)

A instalação compila o [badvpn-udpgw](https://github.com/ambrop72/badvpn) em um commit fixo e o mantém no serviço `vx-udpgw`, escutando apenas em 127.0.0.1:7300, o endereço padrão de UDP do aplicativo. O firewall das contas `vx_` libera somente essa porta local. No aplicativo, ative **Ajustes → DNS e rede → Ativar UDP**. Para acrescentar a uma instalação existente, execute

~~~bash
curl -fsSL https://raw.githubusercontent.com/Fabricio94Bz/VPS-MANAGER-X/main/install.sh | sudo bash -s -- --udpgw
~~~

## Trocar o domínio do painel

Se o Caddy registrar `rateLimited` (o Let's Encrypt limita a 5 certificados por semana para o mesmo nome, o que acontece ao reinstalar a VPS várias vezes), troque o domínio. O novo nome precisa apontar para o IPv4 da VPS. Com sslip.io, basta mudar o prefixo.

~~~bash
curl -fsSL https://raw.githubusercontent.com/Fabricio94Bz/VPS-MANAGER-X/main/install.sh | sudo bash -s -- --dominio vpsmx.IP-COM-HIFENS.sslip.io
~~~

O comando preserva a senha, guarda cópias em /opt/vpsmx/dominio-anterior, espera o novo certificado e atualiza os transportes 8443 e 9443 se estiverem instalados. Sem eles, repita depois com `--completo`. Perfis do aplicativo que usam TLS precisam do novo domínio.

## Menu interativo

Execute `sudo menu`. Use 01 a 09 para administrar contas, 10 para consultar modos, 11 a 19 para ferramentas, 20 para atualizar a tela, 21 a 26 para rede e Telegram e 00 para sair. O limite conta sessões SSH simultâneas. O monitor mostra uma consulta instantânea. O tráfego mostra a taxa por interface durante um segundo. O CSV fica em `/var/lib/vpsmx` com acesso restrito e sem senhas.

Para atualizar apenas o comando de terminal em uma instalação do VPS Manager X com painel e limites, saia do menu atual e execute

~~~bash
curl -fsSL https://raw.githubusercontent.com/Fabricio94Bz/VPS-MANAGER-X/main/install.sh | sudo bash -s -- --atualizar-menu
~~~

A versão anterior fica em `/opt/vpsmx/menu.anterior`. Para restaurar, execute `sudo install -m755 /opt/vpsmx/menu.anterior /usr/local/sbin/menu`. A atualização preserva o painel, os serviços e as contas.

## Ferramentas no painel web

Após entrar, abra **Ferramentas da VPS** pelo navegador. Você pode medir a velocidade da VPS, consultar DNS, conferir a impressão digital SSH e consultar até 25 mudanças de estado e falhas recentes dos serviços, em UTC. O Speedtest consome cerca de 14 MB na VPS e permite uma medição a cada 30 segundos.

Em cada cartão do Telegram, use **Configurar bot**, informe seu ID numérico e o token exclusivo do BotFather e confirme **Salvar e ativar**. Use somente o endereço HTTPS do seu painel. **Ver estado** mostra a opção de ligar ou desligar um bot configurado. O painel não devolve o token salvo ao navegador.

Para adicionar as ferramentas a uma instalação existente com painel e limites, use o comando abaixo. Ele atualiza também o menu e guarda cópias dos arquivos anteriores em /opt/vpsmx/painel-anterior-*.

~~~bash
curl -fsSL https://raw.githubusercontent.com/Fabricio94Bz/VPS-MANAGER-X/main/install.sh | sudo bash -s -- --atualizar-painel
~~~

## Rede e Telegram no terminal

| Opção | Função |
|---|---|
| 21 | Speedtest com [Cloudflare](https://github.com/cloudflare/speedtest). Mede a conexão da VPS até a Cloudflare, com cerca de 14 MB por execução. A latência é HTTP e o resultado varia conforme a rota. |
| 22 | Bot de monitoramento. Use /status para recursos e contagem de contas ou /online para sessões por usuário. |
| 23 | Bot de testes. Use /teste para criar um acesso SSH de 15 minutos com limite de uma sessão. |
| 24 | Consulta DNS do painel ou de outro domínio. |
| 25 | Impressão digital da chave pública SSH Ed25519. |
| 26 | Últimos eventos dos serviços web, guarda de sessões e bots. |

### Configuração opcional dos bots

1. Crie dois bots exclusivos no [BotFather](https://t.me/BotFather) com /newbot. Você também pode configurar apenas um deles. Cada bot exige um token próprio, sem webhook e sem outro processo consultando atualizações.
2. Entre na VPS por SSH, abra `sudo menu` e selecione 22 ou 23. Escolha 1, informe seu ID numérico de usuário Telegram e cole o token no campo oculto. Verifique o nome do bot e o ID antes de confirmar com SIM. Nunca compartilhe o token.
3. Abra uma conversa privada com cada bot e envie /start. Somente o ID autorizado pode usar os comandos. Para consultar o estado, escolha 3 no submenu. Para desligar e desabilitar o início automático, escolha 2. A configuração permanece salva. Revogue o token no BotFather se perder o acesso.
4. O gerador permite um pedido por minuto e até 30 contas com prefixo vx_tg_, incluindo vencidas. Revise as contas com 09 e 15. Remova as antigas com 03. O login temporário passa pela API do Telegram. Evite compartilhar a conversa.

Os bots começam desativados. Cada um usa uma conta de serviço separada, uma regra sudo específica e uma credencial local protegida em /etc/vpsmx-telegram. A comunicação é de saída por HTTPS com a [API do Telegram](https://core.telegram.org/bots/api). Não abra portas extras. Para testar a lógica sem tokens no Ubuntu, execute `python3 tests/telegram.py`.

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
