<p align="center">
  scoop-apps
</p>
<p align="center">
  <a href="https://github.com/kkzzhizhou/scoop-apps"><img alt="GitHub" src="https://img.shields.io/badge/Readme--Style-standard--repository-brightgreen?style=flat-square&color=f83500"/></a>
  <a href="https://github.com/kkzzhizhou/scoop-apps"><img alt="GitHub Repo stars" src="https://img.shields.io/github/stars/kkzzhizhou/scoop-apps?style=flat-square"/></a>
  <a href="https://github.com/kkzzhizhou"><img alt="GitHub user" src="https://img.shields.io/badge/author-kkzzhizhou-brightgreen?style=flat-square"/></a>
</p>


## 介绍

此仓库每天自动合并其他scoop仓库的更新

注意：如果仓库描述文件过时或者安装等问题，请根据仓库根路径的app-contributor-list.csv到相应的仓库提交issues

## 特性

- 每天更新
- 仓库列表根据项目[scoop-directory](https://github.com/rasa/scoop-directory)动态生成
- 自动处理同名文件，并优先采用较新版本, 重名文件以"软件-贡献人ID"重命名
- 自动去重（基于md5)
- json格式检验
- 支持仓库推荐、不推荐列表

## 说明

- 可接受仓库推荐，提交pr至bucket-recommend.txt即可
- 可接受"不维护仓库清理”，需在pr中说明理由，提交pr至bucket-not-recommend.txt即可
- **未对仓库软件来源进行安全检验，请自行甄别恶意软件，或者使用杀毒软件**
- 如果有软件安装问题，请参考仓库根路径的app-contributor-list.csv到相应的仓库提交issues

## 使用方法

```
scoop bucket add apps https://github.com/kkzzhizhou/scoop-apps
```

### 安装部分软件Hash Check Failed



因描述文件更新有概率更新到错误的文件，所以安装时出现“Hash Check Failed”，可以使用`-s`忽略，比如`scoop install xxx -s`即可，不放心的话可以到官网校验，或者根据仓库根路径的app-contributor-list.csv到相应的仓库提交issues

## 感谢

- [scoop-directory](https://github.com/rasa/scoop-directory)

## 合并仓库列表

- kkzzhizhou/scoop-zapps
- HCLonely/my-scoop-bucket
- Weidows-projects/scoop-3rd
- SayCV/scoop-cvp
- ScoopInstaller/PHP
- sliots/ScoopBucket
- ScoopInstaller/Extras
- chawyehsu/dorado
- matthewjberger/scoop-nerd-fonts
- Scoopforge/Extras-CN
- ScoopInstaller/Games
- ScoopInstaller/Java
- ScoopInstaller/Versions
- TheRandomLabs/Scoop-Spotify
- borger/scoop-galaxy-integrations
- ScoopInstaller/Nirsoft
- TheCjw/scoop-retools
- kodybrown/scoop-nirsoft
- TheRandomLabs/scoop-nonportable
- littleli/scoop-clojure
- opsqw/scoop-security
- scoopcn/scoopcn
- ScoopInstaller/Nonportable
- kkzzhizhou/scoop-zapps
- rasa/scoops
- Paxxs/Cluttered-bucket
- kidonng/sushi
- ACooper81/scoop-apps
- cderv/r-bucket
- KNOXDEV/wsl
- ScoopInstaller/PHP
- echoiron/echo-scoop
- ScoopInstaller/Sysinternals
- dodorz/scoop
- hermanjustnu/scoop-emulators
- couleur-tweak-tips/utils
- borger/scoop-emulators
- kiennq/scoop-misc
- cmontage/scoopbucket-third
- ViCrack/scoop-bucket
- akirco/aki-apps
- wangzq/scoop-bucket
- charmbracelet/scoop-bucket
- TheRandomLabs/Scoop-Bucket
- everyx/scoop-bucket
- Qv2ray/mochi
- hu3rror/scoop-muggle
- DoveBoy/Apps
- EFLKumo/jam
- zhoujin7/tomato
- wzv5/ScoopBucket
- TheRandomLabs/Scoop-Python
- amorphobia/siku
- naderi/scoop-bucket
- jonz94/scoop-sarasa-nerd-fonts
- NyaMisty/scoop_bucket_misty
- WinApps-share/WinApps-bucket
- Scoopforge/Extras-Plus
- noql-net/scoop
- Small-Ku/turbo-bucket
- kengwang/scoop-ctftools-bucket
- brian6932/dank-scoop
- ygguorun/scoop-bucket
- aliesbelik/poldi
- ocodo/wezterm-alt-windows-icon-builds
- Velgus/Scoop-Portapps
- batkiz/backit
- asimov-platform/scoop-bucket
- Darkatse/Scoop-Darkatse
- mo-san/scoop-bucket
- SayCV/scoop-cvp
- Weidows-projects/scoop-3rd
- TianXiaTech/scoop-txt
- starise/Scoop-Confetti
- seumsc/scoop-seu
- starise/Scoop-Gaming
- iquiw/scoop-bucket
- 42wim/scoop-bucket
- babo4d/scoop-xrtools
- jfut/scoop-jfut
- 404NetworkError/scoop-bucket
- cc713/ownscoop
- Toddli468/Pentest-Scoop-Bucket
- AkariiinMKII/Scoop4kariiin
- LaelLuo/scoop
- KnotUntied/scoop-fonts
- maboloshi/scoop-private
- AntonOks/scoop-aoks
- natecohen/scoop-av
- aoisummer/scoop-bucket
- rivy/scoop-bucket
- typst-community/scoop-bucket
- p8rdev/scoop-portableapps
- excitoon/scoop-user
- zeldrisho/scoop-bucket
- HUMORCE/nuke
- Myraxion/Rojem-Scoop
- littleli/Scoop-littleli
- bright-angel/scoop-bucket
- Dicklesworthstone/scoop-bucket
- Rinkerbel/scooped
- Deide/deide-bucket
- littleli/Scoop-AtariEmulators
- Darkatse/Scoop-KanColle
- BenjaminMichaelis/Config
- beer-psi/scoop-bucket
- ChinLong/scoop-customize
- jat001/scoop-ox
- nsis-dev/scoop-nsis
- windedge/ladle-bucket
- ShuguangSun/sgs-scoop-bucket
- Locietta/sniffer
- wanstarge/scoopx
- plutotree/scoop-bucket
- younger-1/scoop-it
- The-Simples/scoop-minecraft
- jcwillox/scoop-python
- jingyu9575/scoop-jingyu9575
- Apocalypsor/My-Scoop-Bucket
- se35710/scoop-ibm
