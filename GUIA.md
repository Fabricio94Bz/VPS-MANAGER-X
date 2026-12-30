# SecondVPN e VPS Manager X

## No celular

1. Peça ao administrador o endereço SSH, a impressão digital da chave do servidor e um login. O botão de copiar do painel não inclui a senha.
2. Toque em **Novo servidor**, dê um nome ao perfil e informe o host com a porta SSH, por exemplo `vpn.exemplo.com:22`.
3. Comece por **SSH direto**. Para TLS com SNI ou CONNECT após TLS, preencha também o domínio exato do certificado e a porta do serviço. Use a porta do serviço no campo próprio, mantendo a porta SSH no endereço.
4. Digite o acesso no formato `usuario@senha`, salve e toque em **Conectar**. Confirme a impressão digital com o administrador antes de aceitar. Se mudar, confirme o motivo antes de usar a conta.
5. Para alternar, desconecte, toque no perfil, escolha outro e salve. Para excluir da lista, abra o perfil e toque em **Excluir**. Isso não revoga o usuário no servidor nem limpa o acesso ativo.

## Na VPS

O arquivo install.sh é a base do VPS Manager X para Ubuntu 24.04. Leia README.md antes de instalar. Em uma instalação nova, execute primeiro `sudo bash install.sh`. Espere a emissão do certificado.

Se usou --completo, a extensão já faz parte da instalação. Para instalação manual, revise e execute `sudo bash transportes.sh` uma vez. Requer Caddy com certificado já emitido na pasta padrão, OpenSSH e as portas livres. O script adicional não foi testado do zero em outra VPS. Libere no provedor apenas as portas escolhidas.

| Modo | Porta TCP padrão | Requisito |
|---|---:|---|
| SSH direto | 22 | SSH com encaminhamento TCP permitido |
| HTTP CONNECT | 8080 | CONNECT para o domínio do servidor na porta 22 |
| TLS com SNI | 8443 | TLS válido para o domínio do painel |
| CONNECT após TLS | 9443 | TLS e CONNECT para o mesmo servidor |

O intermediário atende apenas o SSH restrito a contas do grupo vpsmx em 127.0.0.1:2222. O destino do pedido CONNECT é fixo. A porta 22 administrativa não é desligada pelo painel. SSH direto é independente da extensão. O aplicativo também aceita outro servidor SSH compatível, mediante autorização de seu administrador.

Confira a chave com `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. Para os serviços, use `systemctl status vx-sshd vx-relay@8080 vx-relay@8443 vx-relay@9443`. Para desativar um serviço use o painel em **Protocolos e configuração do app**. Isso encerra conexões nessa porta. Os serviços TLS reiniciam quando o certificado do Caddy muda.

O APK é de desenvolvimento. Antes de distribuir, use sua própria chave de lançamento, revise as licenças das dependências e valide em outros modelos e redes. Não há senha administrativa ou de usuário embutida no APK.
