# Réglages zsh pour la complétion des commandes steami-* (sourcé par /etc/zsh/zshrc).
# Groupes, titres et options visibles dès la touche Tab pour guider les élèves.
zstyle ':completion:*:steami-*:*' group-name ''
zstyle ':completion:*:steami-*:*' format '%B%F{cyan}-- %d --%f%b'
zstyle ':completion:*:steami-*:*' complete-options true
