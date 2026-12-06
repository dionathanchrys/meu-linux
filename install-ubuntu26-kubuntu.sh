#!/bin/bash
# Instalação do ambiente para Kubuntu / Ubuntu 26.04 (resolute)
# Uso: sudo bash install-ubuntu26-kubuntu.sh  (via sudo a partir do SEU usuário, nunca logado como root)
set -o pipefail

# Cons
download_dir=/install-script
brew_prefix=/home/linuxbrew/.linuxbrew

# Vars
v_kubectl=1.35
v_veracrypt=1.26.29
url_veracrypt="https://launchpad.net/veracrypt/trunk/${v_veracrypt}/+download/veracrypt-${v_veracrypt}-Ubuntu-26.04-amd64.deb"
codename=$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
os_version=$(. /etc/os-release && echo "$VERSION_ID")

####################################################################
# Funções
####################################################################
# Roda um comando como o usuário que chamou o sudo (o brew não roda como root)
as_user() {
  runuser -u "$target_user" -- env HOME="$target_home" "$@"
}

# add_key <url> <destino>: baixa a chave e converte para o formato do apt
add_key() {
  curl -fsSL "$1" | gpg --dearmor --yes -o "$2" && chmod 644 "$2" || echo "ERRO: falha ao baixar a chave $1"
}

# add_source <nome> <uri> <suite> <componentes|-> <chave>: cria /etc/apt/sources.list.d/<nome>.sources
add_source() {
  {
    echo "Types: deb"
    echo "URIs: $2"
    echo "Suites: $3"
    [ "$4" != "-" ] && echo "Components: $4"
    echo "Signed-By: $5"
  } > "/etc/apt/sources.list.d/$1.sources"
}

# append_once <arquivo> <linha>: adiciona a linha no arquivo do usuário só se ainda não existir
append_once() {
  grep -qxF -- "$2" "$1" 2>/dev/null || printf '%s\n' "$2" | as_user tee -a "$1" > /dev/null
}

####################################################################
# Validações
####################################################################
if [ "$EUID" -ne 0 ]; then
  echo "Execute com sudo: sudo $0"
  exit 1
fi

target_user="${SUDO_USER:-}"
if [ -z "$target_user" ] || [ "$target_user" = "root" ]; then
  echo "Execute via sudo a partir do seu usuário (não direto como root): ele será o dono do brew, zsh e ssh."
  exit 1
fi
target_home=$(getent passwd "$target_user" | cut -d: -f6)
# uid:gid numérico: no 26.04 o chown (uutils) não aceita "usuario:" e o grupo principal pode ter espaço no nome
target_owner="$(id -u "$target_user"):$(id -g "$target_user")"

if [ "$os_version" != "26.04" ]; then
  echo "AVISO: este script foi ajustado para o Ubuntu/Kubuntu 26.04 e você está no $os_version ($codename)."
fi
echo "Usuário: $target_user | Home: $target_home | Codinome: $codename"
read -r -p "Pressione ENTER para continuar (CTRL+C cancela)"
####################################################################
mkdir -p "$download_dir"
cd "$download_dir" || exit 1

echo " " && echo "Atualizando sistema (apt UPDATE)" && echo " "
apt update
apt install -y ca-certificates curl wget gnupg
install -m 0755 -d /etc/apt/keyrings

#Adicionando repos
echo " " && echo "Adicionando repos Sublime Text" && echo " "
add_key https://download.sublimetext.com/sublimehq-pub.gpg /etc/apt/keyrings/sublimehq.gpg
add_source sublime-text https://download.sublimetext.com/ apt/stable/ - /etc/apt/keyrings/sublimehq.gpg

echo " " && echo "Adicionando repos VS Code e Azure CLI (mesma chave Microsoft)" && echo " "
add_key https://packages.microsoft.com/keys/microsoft.asc /usr/share/keyrings/microsoft.gpg
add_source vscode https://packages.microsoft.com/repos/code stable main /usr/share/keyrings/microsoft.gpg
add_source azure-cli https://packages.microsoft.com/repos/azure-cli/ "$codename" main /usr/share/keyrings/microsoft.gpg

echo " " && echo "Adicionando repos Microsoft Edge" && echo " "
add_source microsoft-edge https://packages.microsoft.com/repos/edge stable main /usr/share/keyrings/microsoft.gpg

echo " " && echo "Adicionando repos Docker" && echo " "
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
add_source docker https://download.docker.com/linux/ubuntu "$codename" stable /etc/apt/keyrings/docker.asc

echo " " && echo "Adicionando repos Kubernetes" && echo " "
add_key "https://pkgs.k8s.io/core:/stable:/v${v_kubectl}/deb/Release.key" /etc/apt/keyrings/kubernetes-apt-keyring.gpg
add_source kubernetes "https://pkgs.k8s.io/core:/stable:/v${v_kubectl}/deb/" / - /etc/apt/keyrings/kubernetes-apt-keyring.gpg
# O repo do GCloud também publica um pacote "kubectl" (versão 1:5xx) que ganharia do repo do Kubernetes sem o pin
cat > /etc/apt/preferences.d/kubectl <<EOF
Package: kubectl
Pin: origin pkgs.k8s.io
Pin-Priority: 1001
EOF

echo " " && echo "Adicionando repos Postgres" && echo " "
install -d /usr/share/postgresql-common/pgdg
curl -fsSL -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc https://www.postgresql.org/media/keys/ACCC4CF8.asc
add_source pgdg https://apt.postgresql.org/pub/repos/apt "${codename}-pgdg" main /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc

echo " " && echo "Adicionando repos GCloud CLI" && echo " "
add_key https://packages.cloud.google.com/apt/doc/apt-key.gpg /usr/share/keyrings/cloud.google.gpg
add_source google-cloud-sdk https://packages.cloud.google.com/apt cloud-sdk main /usr/share/keyrings/cloud.google.gpg

echo " " && echo "Adicionando repos Slack Desktop" && echo " "
add_key https://packagecloud.io/slacktechnologies/slack/gpgkey /usr/share/keyrings/slack.gpg
echo "deb [signed-by=/usr/share/keyrings/slack.gpg] https://packagecloud.io/slacktechnologies/slack/debian/ jessie main" > /etc/apt/sources.list.d/slack.list

echo " " && echo "Adicionando repos HashiCorp (Terraform)" && echo " "
add_key https://apt.releases.hashicorp.com/gpg /usr/share/keyrings/hashicorp-archive-keyring.gpg
add_source hashicorp https://apt.releases.hashicorp.com "$codename" main /usr/share/keyrings/hashicorp-archive-keyring.gpg

echo " " && echo "Adicionando repos VirtualBox" && echo " "
add_key https://www.virtualbox.org/download/oracle_vbox_2016.asc /usr/share/keyrings/oracle-virtualbox-2016.gpg
add_source virtualbox https://download.virtualbox.org/virtualbox/debian "$codename" contrib /usr/share/keyrings/oracle-virtualbox-2016.gpg

echo " " && echo "Adicionando repos Spotify" && echo " "
add_key https://download.spotify.com/debian/pubkey_5384CE82BA52C83A.gpg /etc/apt/keyrings/spotify.gpg
# Formato .list de propósito: o pacote cria o próprio spotify.list se ele não existir e o apt reclama de repo duplicado
echo "deb [signed-by=/etc/apt/keyrings/spotify.gpg] https://repository.spotify.com stable non-free" > /etc/apt/sources.list.d/spotify.list

echo " " && echo "Adicionando repos FreeLens" && echo " "
curl -fsSL https://raw.githubusercontent.com/freelensapp/freelens/refs/heads/main/freelens/build/apt/freelens.asc -o /etc/apt/keyrings/freelens.asc
chmod a+r /etc/apt/keyrings/freelens.asc
add_source freelens https://github.com/freelensapp/freelens/releases/latest/download ./ - /etc/apt/keyrings/freelens.asc

#Atualizando sistema
echo " " && echo "Atualizando sistema (apt UPDATE)" && echo " "
apt update
echo " " && echo "Atualizando sistema (apt UPGRADE)" && echo " "
apt upgrade -y

#Google Chrome
echo " " && echo "Baixando Google Chrome" && echo " "
wget -O $download_dir/google-chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
echo " " && echo "Instalando Google Chrome" && echo " "
apt install -y $download_dir/google-chrome.deb

#Git
echo " " && echo "Instalando Git" && echo " "
apt install -y git

#Slack
echo " " && echo "Instalando Slack" && echo " "
apt install -y slack-desktop

#Postman
echo " " && echo "Baixando Postman" && echo " "
wget -O $download_dir/postman.tar.gz https://dl.pstmn.io/download/latest/linux_64
echo " " && echo "Instalando Postman" && echo " "
tar -xf $download_dir/postman.tar.gz -C /opt
ln -sf /opt/Postman/Postman /usr/local/bin/Postman

#Sublime Text
echo " " && echo "Instalando Sublime Text" && echo " "
apt install -y sublime-text

#Sublime Merge
echo " " && echo "Instalando Sublime Merge" && echo " "
apt install -y sublime-merge
ln -sf /opt/sublime_merge/sublime_merge /usr/local/bin/sublime_merge

#VS Code
echo " " && echo "Instalando VS Code" && echo " "
apt install -y code

#VeraCrypt
echo " " && echo "Baixando VeraCrypt" && echo " "
wget -O $download_dir/veracrypt.deb $url_veracrypt
echo " " && echo "Instalando Veracrypt" && echo " "
apt install -y $download_dir/veracrypt.deb

#Telnet
echo " " && echo "Instalando Telnet" && echo " "
apt install -y telnet

# No Kubuntu já existe um gerenciador de área de transferência, então não é necessário instalar o Parcellite.
# #Parcellite
# echo " " && echo "Instalando Parcellite" && echo " "
# apt install -y parcellite

#Remmina
echo " " && echo "Instalando Remmina" && echo " "
apt install -y remmina

#Flameshot
echo " " && echo "Instalando Flameshot" && echo " "
apt install -y flameshot

#Filezilla
echo " " && echo "Instalando Filezilla" && echo " "
apt install -y filezilla

#Putty
echo " " && echo "Instalando Putty" && echo " "
apt install -y putty

#VLC
echo " " && echo "Instalando VLC" && echo " "
apt install -y vlc

#Spotify
echo " " && echo "Instalando Spotify" && echo " "
apt install -y spotify-client

#OBS Studio
echo " " && echo "Instalando OBS Studio" && echo " "
apt install -y obs-studio

#Docker
echo " " && echo "Instalando Docker Engine e Docker Compose" && echo " "
apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
##Adicionando usuário ao grupo docker (precisa sair e entrar na sessão para valer)
echo " " && echo "Adicionando usuário ao grupo docker" && echo " "
usermod -aG docker "$target_user" 2> /dev/null || gpasswd -a "$target_user" docker

#Kubernetes
echo " " && echo "Instalando kubectl" && echo " "
apt install -y kubectl

##FreeLens
echo " " && echo "Instalando FreeLens" && echo " "
apt install -y freelens

#VirtualBox
echo " " && echo "Instalando VirtualBox" && echo " "
apt install -y dkms virtualbox-7.2

# Postgres Client
echo " " && echo "Instalando Postgres Client" && echo " "
apt install -y postgresql-client-14 postgresql-client-15 postgresql-client-16

# GCloud CLI
echo " " && echo "Instalando GCloud CLI" && echo " "
apt install -y google-cloud-cli

# Azure CLI
echo " " && echo "Instalando Azure CLI" && echo " "
apt install -y azure-cli

# Terraform
echo " " && echo "Instalando Terraform" && echo " "
apt install -y terraform

#Microsoft Edge
echo " " && echo "Instalando Microsoft Edge" && echo " "
apt install -y microsoft-edge-stable

#Obsidian (não tem repo apt: pega o .deb da última release no GitHub)
echo " " && echo "Baixando Obsidian" && echo " "
url_obsidian=$(curl -fsSL https://api.github.com/repos/obsidianmd/obsidian-releases/releases/latest | grep -o 'https://[^"]*_amd64\.deb' | head -1)
if [ -n "$url_obsidian" ]; then
  wget -O $download_dir/obsidian.deb "$url_obsidian"
  echo " " && echo "Instalando Obsidian" && echo " "
  apt install -y $download_dir/obsidian.deb
else
  echo "ERRO: não achei o .deb do Obsidian (limite da API do GitHub?). Baixe em https://obsidian.md/download"
fi

#Go (tarball oficial em /usr/local/go, igual ao note atual)
echo " " && echo "Instalando Go" && echo " "
go_version=$(curl -fsSL "https://go.dev/VERSION?m=text" | head -1)
if [ -z "$go_version" ]; then
  echo "ERRO: não consegui descobrir a última versão do Go"
elif [ "$(/usr/local/go/bin/go env GOVERSION 2> /dev/null)" = "$go_version" ]; then
  echo "Go $go_version já instalado"
else
  wget -O $download_dir/go.tar.gz "https://go.dev/dl/${go_version}.linux-amd64.tar.gz" \
    && rm -rf /usr/local/go \
    && tar -C /usr/local -xzf $download_dir/go.tar.gz
fi

# Utilitários
echo " " && echo "Instalando utilitários (jq, yq, fzf, vim, traceroute, pip, venv)" && echo " "
apt install -y jq yq fzf vim traceroute python3-pip python3-venv

#Terminator (terminal padrão)
# libkf6config-bin traz o kwriteconfig6, que grava a configuração do KDE
echo " " && echo "Instalando Terminator" && echo " "
apt install -y terminator libkf6config-bin
##Padrão do sistema (x-terminal-emulator: VS Code, scripts, etc.)
update-alternatives --set x-terminal-emulator /usr/bin/terminator
##Padrão do KDE (Dolphin "Abrir terminal aqui", etc.): é o mesmo que System Settings > Aplicativos padrão > Emulador de terminal
as_user kwriteconfig6 --file kdeglobals --group General --key TerminalApplication terminator
as_user kwriteconfig6 --file kdeglobals --group General --key TerminalService terminator.desktop

#Anydesk
# echo " " && echo "Baixando libpangox" && echo " "
# wget -O $download_dir/libpangox.deb http://ftp.us.debian.org/debian/pool/main/p/pangox-compat/libpangox-1.0-0_0.0.2-5.1_amd64.deb

# echo " " && echo "Instalando libpangox" && echo " "
# apt install $download_dir/libpangox.deb

# echo " " && echo "Baixando Anydesk" && echo " "
# wget -O $download_dir/anydesk.deb https://download.anydesk.com/linux/anydesk_6.2.0-1_amd64.deb

# echo " " && echo "Instalando Anydesk" && echo " "
# apt install -y $download_dir/anydesk.deb

#Precisa para funcionar copy do K9S (Kubuntu 26.04 é só Wayland, o xclip não serve)
apt install -y wl-clipboard

#Homebrew (não roda como root: o prefixo é criado aqui e entregue ao usuário)
echo " " && echo "Instalando Homebrew" && echo " "
apt install -y build-essential procps curl file git
if [ ! -x "$brew_prefix/bin/brew" ]; then
  mkdir -p "$brew_prefix"
  chown -R "$target_owner" /home/linuxbrew
  as_user env NONINTERACTIVE=1 HOMEBREW_NO_SUDO=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

echo " " && echo "Instalando Stern, K9S e Kind via brew" && echo " "
as_user "$brew_prefix/bin/brew" install stern k9s kind

echo " " && echo "Instalando demais ferramentas via brew" && echo " "
as_user "$brew_prefix/bin/brew" install helm kustomize opentofu grpcurl cloudflared opencode loft-sh/tap/vcluster

#ZSH
echo " " && echo "Instalando ZSH" && echo " "
apt install -y zsh

echo " " && echo "Instalando Oh My Zsh" && echo " "
as_user env RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended

echo " " && echo "Configurando ZSH como default" && echo " "
chsh -s "$(command -v zsh)" "$target_user" || echo "AVISO: chsh falhou (usuário de domínio?). Defina o shell no perfil do Konsole ou no sssd."

#Tema do Oh My Zsh: intheloop com hora e data no lado direito do prompt (RPROMPT)
# Fica em custom/themes, que tem prioridade sobre o tema de mesmo nome do Oh My Zsh e não é sobrescrito nas atualizações
echo " " && echo "Instalando tema intheloop (com data e hora)" && echo " "
as_user mkdir -p "$target_home/.oh-my-zsh/custom/themes"
as_user tee "$target_home/.oh-my-zsh/custom/themes/intheloop.zsh-theme" > /dev/null <<'EOF'
# A multiline prompt with username, hostname, full path, return status, git branch, git dirty status, git remote status
# Customizado: RPROMPT com hora (%*) e data (20%D = 20yy-mm-dd)

local return_status="%{$fg[red]%}%(?..⏎)%{$reset_color%}"

local host_color="green"
if [ -n "$SSH_CLIENT" ]; then
  local host_color="red"
fi

PROMPT='
%{$fg_bold[grey]%}[%{$reset_color%}%{$fg_bold[${host_color}]%}%n@%m%{$reset_color%}%{$fg_bold[grey]%}]%{$reset_color%} %{$fg_bold[blue]%}%10c%{$reset_color%} $(git_prompt_info) $(git_remote_status)
%{$fg_bold[cyan]%}❯%{$reset_color%} '

RPROMPT='${return_status}%{$reset_color%} %* - 20%D'

ZSH_THEME_GIT_PROMPT_PREFIX="%{$fg[grey]%}(%{$fg[red]%}"
ZSH_THEME_GIT_PROMPT_SUFFIX="%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_DIRTY="%{$fg[grey]%}) %{$fg[yellow]%}⚡%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_CLEAN="%{$fg[grey]%})"
ZSH_THEME_GIT_PROMPT_BEHIND_REMOTE="%{$fg_bold[magenta]%}↓%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_AHEAD_REMOTE="%{$fg_bold[magenta]%}↑%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_DIVERGED_REMOTE="%{$fg_bold[magenta]%}↕%{$reset_color%}"
EOF
as_user sed -i 's/^ZSH_THEME=.*/ZSH_THEME="intheloop"/' "$target_home/.zshrc"

#Brew no PATH (antes das completions, que dependem dos binários do brew)
append_once "$target_home/.zshrc" "eval \"\$($brew_prefix/bin/brew shellenv zsh)\""
append_once "$target_home/.bashrc" "eval \"\$($brew_prefix/bin/brew shellenv bash)\""

#Go no PATH
append_once "$target_home/.zshrc" 'export PATH=$PATH:/usr/local/go/bin'
append_once "$target_home/.bashrc" 'export PATH=$PATH:/usr/local/go/bin'

#Auto completions
for tool in kubectl stern kind k9s helm vcluster; do
  append_once "$target_home/.zshrc" "source <($tool completion zsh)"
  append_once "$target_home/.bashrc" "source <($tool completion bash)"
done

#SSH config (Azure DevOps)
echo " " && echo "Configurando SSH para Azure DevOps" && echo " "
install -d -m 700 "$target_home/.ssh"
chown "$target_owner" "$target_home/.ssh"
if ! grep -q '^Host ssh.dev.azure.com' "$target_home/.ssh/config" 2> /dev/null; then
  cat >> "$target_home/.ssh/config" <<'EOF'
Host vs-ssh.visualstudio.com
    HostName vs-ssh.visualstudio.com
    User git
    IdentityFile ~/path/to/your/private/key
    PubkeyAcceptedAlgorithms +ssh-rsa
    HostkeyAlgorithms +ssh-rsa

Host ssh.dev.azure.com
    HostName ssh.dev.azure.com
    User git
    IdentityFile ~/path/to/your/private/key
    PubkeyAcceptedAlgorithms +ssh-rsa
    HostkeyAlgorithms +ssh-rsa
EOF
fi
chown "$target_owner" "$target_home/.ssh/config"
chmod 600 "$target_home/.ssh/config"

echo " "
echo "Finalizado. Pendências manuais:"
echo " - Saia e entre na sessão (grupo docker e zsh como shell)"
echo " - Ajuste o IdentityFile em $target_home/.ssh/config"
echo " - Ctrl+Alt+T continua abrindo o Konsole (atalho do próprio Konsole): troque em Configurações do Sistema > Atalhos"
