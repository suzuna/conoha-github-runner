# conoha-github-runner

GitHub Actions のジョブ1つのために ConoHa VPS のサーバーを Terraform で1台立て、self-hosted runner として動かし、終わったら消す reusable workflow。GitHub-hosted の6時間制限を超える長いジョブや、無料枠を食いたくない重いジョブを、時間課金のサーバーで動かす。

```
up    （GitHub-hosted）: サーバーを作り、呼び出し側のリポジトリにランナーを登録する
build （self-hosted） : ConoHa のサーバーの上で本処理を動かす（呼び出し側が書く）
down  （GitHub-hosted）: サーバーを消す
```

Terraform の state は up の中で使い捨てにし、down には作ったリソースの ID だけを渡す構成のため、state のリモートバックエンドは不要。

> [!IMPORTANT]
> - `uses:` は、次のどちらかの形で呼ぶこと（理由は「注意」の章を参照のこと）
>   - このリポジトリを、自分で読んで信頼できると判断したコミットのフル SHA で呼ぶ（`suzuna/conoha-github-runner/...@<SHA>`）
>   - このリポジトリをフォークし、そのフォークを呼ぶ（`<フォーク先の owner>/conoha-github-runner/...@<ref>`）
> - 呼び出し側で write 権限を持つ人は、ワークフローを書き換えれば Secrets を取り出せる。PAT は Administration の write を持つので、リポジトリの管理者と同じことができるようになる。ConoHa の認証情報からは、そのアカウントのサーバーを作ったり消したりできる。自分しか write 権限を持たないリポジトリで使うこと
> - build の中のコードから、ランナーの登録トークン（発行から1時間、何度でも使える）を読める。build で使うパッケージなどが乗っ取られると、呼び出し側のリポジトリに攻撃者のランナーを登録されるおそれがある。呼び出し側のリポジトリにほかの self-hosted のジョブがあるなら使わないこと

## セットアップ

ここから先の「呼び出し側」は、`uses:` でこのリポジトリのワークフローを呼ぶリポジトリのこと。private にしておく。

1. ConoHa のコントロールパネルの「VPS」→「API」→「+ ユーザー」で API ユーザーを作り、ユーザー ID（ユーザー名ではない）、パスワード、テナント ID を控える
2. GitHub で Fine-grained PAT を作る。Repository access は呼び出し側のリポジトリ、権限は Administration の Read and write。PAT は作ったときにしか表示されないので、3で登録するまで控えておく。登録したら控えは消す
3. 呼び出し側の Settings → Secrets and variables → Actions に、Secret を4つ登録する

| 名前 | 値 |
|---|---|
| `CONOHAVPS_USER_ID` | API ユーザーのユーザー ID |
| `CONOHAVPS_PASSWORD` | API ユーザーのパスワード |
| `CONOHAVPS_TENANT_ID` | テナント ID |
| `RUNNER_PAT` | PAT |

gh で登録する場合は、値をコマンドの引数に乗せないようにする（`RUNNER_PAT` は入力を聞かれるので、2で作った PAT を貼り付ける）。

```bash
CALLER=<owner>/<呼び出し側のリポジトリ>
printf '%s' "$CONOHAVPS_USER_ID" | gh secret set CONOHAVPS_USER_ID -R "$CALLER"
printf '%s' "$CONOHAVPS_PASSWORD" | gh secret set CONOHAVPS_PASSWORD -R "$CALLER"
printf '%s' "$CONOHAVPS_TENANT_ID" | gh secret set CONOHAVPS_TENANT_ID -R "$CALLER"
gh secret set RUNNER_PAT -R "$CALLER"
```

## 使い方

呼び出し側に、up / build / down の3ジョブを持つワークフローを置く。

```yaml
name: weekly-batch

on:
  workflow_dispatch:

# self-hosted で動く build の GITHUB_TOKEN を、リポジトリのデフォルト権限のままにしない
permissions:
  contents: read

jobs:
  up:
    uses: suzuna/conoha-github-runner/.github/workflows/runner-up.yml@<コミット SHA>
    with:
      flavor: g2l-t-c3m2
      image: vmi-ubuntu-26.04-amd64
      volume_size: 100
      install_docker: false
    secrets:
      CONOHAVPS_USER_ID: ${{ secrets.CONOHAVPS_USER_ID }}
      CONOHAVPS_PASSWORD: ${{ secrets.CONOHAVPS_PASSWORD }}
      CONOHAVPS_TENANT_ID: ${{ secrets.CONOHAVPS_TENANT_ID }}
      RUNNER_PAT: ${{ secrets.RUNNER_PAT }}

  build:
    needs: up
    runs-on: ${{ needs.up.outputs.label }}
    timeout-minutes: 900 # ジョブより長くする（デフォルトは360分）
    steps:
      - uses: actions/checkout@v7
      - run: ./run-batch.sh

  down:
    needs: [up, build]
    # build が失敗しても必ず消す。up が飛ばされたときは動かさない（up の出力がないと down は失敗する）
    if: ${{ always() && needs.up.result != 'skipped' }}
    uses: suzuna/conoha-github-runner/.github/workflows/runner-down.yml@<コミット SHA>
    with:
      resources: ${{ needs.up.outputs.resources }}
    secrets:
      CONOHAVPS_USER_ID: ${{ secrets.CONOHAVPS_USER_ID }}
      CONOHAVPS_PASSWORD: ${{ secrets.CONOHAVPS_PASSWORD }}
      CONOHAVPS_TENANT_ID: ${{ secrets.CONOHAVPS_TENANT_ID }}
      RUNNER_PAT: ${{ secrets.RUNNER_PAT }}
```

サーバーに入れるのは、ランナーが動くのに要るものだけ（ランナーは sudo のない `runner` ユーザーで動く）。ほかのツールが要るなら、`install_docker: true` にして、build を `container:` で動かす（docker グループは実質 root）。

サーバーを2台使うときは、up / build / down の組をジョブ名を変えてもう1つ書く。

### 入力と出力

up の入力（どれも省略できない。`flavor` と `image` は空文字にもできない）

| 入力 | 必須 | 内容 |
|---|---|---|
| `flavor` | 必須 | フレーバー名（下の表。例：`g2l-t-c3m2`） |
| `image` | 必須 | イメージ名（例：`vmi-ubuntu-26.04-amd64`） |
| `volume_size` | 必須 | ブートボリューム（GB）。512MB プランは 30、それ以外は 100 / 200 / 500 |
| `install_docker` | 必須 | Docker を入れるか（`true` / `false`） |

up の出力

| 出力 | 渡す先 |
|---|---|
| `label` | build の `runs-on` |
| `resources` | down の入力 `resources`（作ったリソースの ID） |

down の入力は `resources`（必須）だけ。

### フレーバーとイメージ

`flavor` と `image` には名前を渡す（例：`flavor: g2l-t-c3m2`（CPU 3コア、メモリ 2GB）、`image: vmi-ubuntu-26.04-amd64`（Ubuntu 26.04））。使える名前は、前もって手元で `./scripts/conoha-ids.sh list` で調べておく。

```
flavor: g2l-t-c3m2             --> flavor ID ------------------+
                                                               +--> server
image:  vmi-ubuntu-26.04-amd64 --> image ID  --> boot volume --+
```

名前から先（ID に直してサーバーを作る）は、up の中で Terraform が毎回やる。

- スクリプトは名前を調べるためだけのもので、ワークフローの中では使わない。このリポジトリを clone して、`CONOHAVPS_*` を環境変数に入れてから `./scripts/conoha-ids.sh list` を実行する
- ConoHa 公式の Provider には名前から ID を引くデータソースがないので、変換だけ OpenStack Provider を使っている。認証情報は同じものなので、Secret は増えない

フレーバーの主なものは次のとおり（2026年12月時点）。`g2l-t-` で始まるものを使う。

| `flavor` | コア | メモリ |
|---|---|---|
| `g2l-t-c1m512` | 1 | 512 MB |
| `g2l-t-c2m1` | 2 | 1 GB |
| `g2l-t-c3m2` | 3 | 2 GB |
| `g2l-t-c4m4` | 4 | 4 GB |
| `g2l-t-c6m12` | 6 | 12 GB |
| `g2l-t-c8m24` | 8 | 24 GB |
| `g2l-t-c12m48` | 12 | 48 GB |
| `g2l-t-c24m96` | 24 | 96 GB |
| `g2l-t-c40m128` | 40 | 128 GB |

- `g2l-t-c1m512` を使うときは、次の2つに気をつける
  - `volume_size: 30` にする。512MB プランのブートボリュームは 30GB だけ
  - 最低メモリが 1GB のイメージでは作れない。Ubuntu（`vmi-ubuntu-26.04-amd64`）も最低メモリが 1GB なので、`image` を別のものにする
- 2025年3月に 8GB 以上のプランのメモリが1.5倍に増え（8 → 12GB、16 → 24GB など）、一覧には増える前のフレーバー（`g2l-t-c6m8` など）も残っている。表には増えたあとのものだけを載せた

## 注意

- `uses:` をブランチやタグで呼ぶと、このリポジトリに後から入った変更が、渡した ConoHa の認証情報と PAT を持って実行される。Terraform も `uses` の `@` で決まったコミットから取り、Terraform のバージョンもワークフローで固定しているので、`uses` をフル SHA にすればこのリポジトリのぶんは固定される。ただし `install_docker: true` のときの Docker のインストールスクリプト（get.docker.com）と、OS のパッケージは、実行した時点のものが入る
- 呼び出し側を public にしない。フォークからの PR で、自分のサーバーの上で他人のコードが動く
- サーバーは build が終わると消える。結果は build の中で外部に送る
- build が失敗したあとは「Re-run all jobs」で再実行する。「Re-run failed jobs」だと up が動かず、build がランナーを24時間待つ。down だけが失敗したときは「Re-run failed jobs」でよい
- 課金は1時間単位の切り上げ。数分のジョブでも1時間ぶんかかる
- ランナーは sudo のない `runner` ユーザーで動く。Docker が要るなら `install_docker: true`（docker グループは実質 root）
- self-hosted でも1ジョブは最大5日

## サーバーが残ったとき

down は destroy のあと、名前でサーバー・ボリューム・セキュリティグループを探す。残っていれば失敗し、名前と ID をエラーに出す。state に載らなかったもの（apply の途中で強制終了されたときなど）もここで見つかる。

ワークフローを強制キャンセルしたときや down が失敗したときは、サーバーが残って課金が続く。まず down だけを再実行してみる。

それでも残ったら、ConoHa のコントロールパネルで `gha-<run_id>-<attempt>-<乱数>` という名前のサーバー、ボリューム（`...-boot`）、セキュリティグループを、この順に消す。

## フォークするとき

- 呼び出し側の `uses` をフォーク先に変える（Terraform は `uses` で呼んだリポジトリから取るので、ほかに変えるところはない）
- フォーク先が private なら、PAT にフォーク先の Contents の Read-only を足し、フォーク先の Settings → Actions → General → Access で自分の他のリポジトリからの利用を許可する
