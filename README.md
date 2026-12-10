# conoha-github-runner

GitHub Actions のジョブ1つのために ConoHa VPS のサーバーを Terraform で1台立て、self-hosted runner として動かし、終わったら消す reusable workflow です。サーバーは時間課金なので、動いているあいだのぶんだけ払えば済みます。

GitHub-hosted の6時間制限を超える長いジョブや、無料枠を食いたくない重いジョブを、自分のリポジトリから呼んで動かす用途を想定しています。

```
up    （GitHub-hosted）: サーバーを作り、呼び出し側のリポジトリにランナーを登録し、オンラインになるまで待つ
build （self-hosted） : ConoHa のサーバーの上で本処理を動かす
down  （GitHub-hosted）: サーバーを消す
```

up と down はこのリポジトリの reusable workflow（`runner-up.yml` / `runner-down.yml`）で、build は呼び出し側が自由に書きます。Terraform の state は age で暗号化して up から down へ成果物で受け渡すので、state の置き場（バックエンド）はいりません。

## 必要なもの

- ConoHa VPS（Ver.3.0）のアカウントと API ユーザー
- GitHub の Fine-grained PAT（ランナーの登録用）
- [age](https://github.com/FiloSottile/age)（state の暗号化用。手元で鍵を作るときだけ使う）
- ランナーを登録する、呼び出し側の private リポジトリ

## セットアップ

ここから先の「呼び出し側」は、ジョブを動かしたいあなたのリポジトリのことです。

### 1. ConoHa の API ユーザーを作る

コントロールパネルの「VPS」→「API」→「+ ユーザー」で作り、同じ画面でユーザー ID、パスワード、テナント ID を控えます。使うのはユーザー名ではなくユーザー ID です。

### 2. PAT を作る

GitHub の Settings → Developer settings → Personal access tokens → Fine-grained tokens で作ります。

- Repository access：呼び出し側のリポジトリ
- Repository permissions：Administration を Read and write（ランナーの登録トークンを取るため。`GITHUB_TOKEN` では取れません）

### 3. age の鍵を作る

```bash
age-keygen -o key.txt
```

`key.txt` はパスワードマネージャーなどに保管してください。down が失敗したときに、手で state を復号して消すのに使います（GitHub に登録した Secret は読み出せません）。

### 4. 呼び出し側に Secrets と Variable を登録する

呼び出し側のリポジトリの Settings → Secrets and variables → Actions に登録します。

| 名前 | 種類 | 値 |
|---|---|---|
| `CONOHAVPS_USER_ID` | Secret | API ユーザーのユーザー ID |
| `CONOHAVPS_PASSWORD` | Secret | API ユーザーのパスワード |
| `CONOHAVPS_TENANT_ID` | Secret | テナント ID |
| `RUNNER_ADMIN_TOKEN` | Secret | 2 の PAT |
| `AGE_KEY` | Secret | `key.txt` の中身 |
| `AGE_PUBLIC_KEY` | Variable | `age1` で始まる公開鍵（`age-keygen -y key.txt` で表示される） |

`CONOHAVPS_*` は ConoHa 公式 Terraform Provider が読む環境変数と同じ名前です。

gh を使う場合は次のとおりです。値はコマンドの引数に乗せず、パイプか入力で渡します。

```bash
CALLER=<owner>/<呼び出し側のリポジトリ>
printf '%s' "$CONOHAVPS_USER_ID"   | gh secret set CONOHAVPS_USER_ID   -R "$CALLER"
printf '%s' "$CONOHAVPS_PASSWORD"  | gh secret set CONOHAVPS_PASSWORD  -R "$CALLER"
printf '%s' "$CONOHAVPS_TENANT_ID" | gh secret set CONOHAVPS_TENANT_ID -R "$CALLER"
gh secret set RUNNER_ADMIN_TOKEN -R "$CALLER"   # 入力を聞かれるので PAT を貼る
gh secret set AGE_KEY -R "$CALLER" < key.txt
gh variable set AGE_PUBLIC_KEY -R "$CALLER" --body "$(age-keygen -y key.txt)"
gh secret list -R "$CALLER"; gh variable list -R "$CALLER"   # Secret 5つと Variable 1つ
```

## 使い方

呼び出し側のリポジトリに、up / build / down の3ジョブを持つワークフローを置きます。

```yaml
name: weekly-batch

on:
  schedule:
    - cron: "0 15 * * 5"
  workflow_dispatch:

jobs:
  up:
    uses: suzuna/conoha-github-runner/.github/workflows/runner-up.yml@<コミット SHA>
    with:
      age_public_key: ${{ vars.AGE_PUBLIC_KEY }}
      flavor: g2l-t-c3m2 # 省略すると 1GB プラン
      runner_ref: <コミット SHA> # uses の @ と同じものにする
    secrets:
      CONOHAVPS_USER_ID: ${{ secrets.CONOHAVPS_USER_ID }}
      CONOHAVPS_PASSWORD: ${{ secrets.CONOHAVPS_PASSWORD }}
      CONOHAVPS_TENANT_ID: ${{ secrets.CONOHAVPS_TENANT_ID }}
      RUNNER_ADMIN_TOKEN: ${{ secrets.RUNNER_ADMIN_TOKEN }}

  build:
    needs: up
    runs-on: [self-hosted, "${{ needs.up.outputs.label }}"]
    timeout-minutes: 900 # デフォルトは360分。長いジョブでは必ず書く
    steps:
      - uses: actions/checkout@v7
      - run: ./run-batch.sh

  down:
    needs: [up, build]
    if: always() # build が失敗しても必ず消す
    uses: suzuna/conoha-github-runner/.github/workflows/runner-down.yml@<コミット SHA>
    with:
      runner_ref: <コミット SHA>
    secrets:
      CONOHAVPS_USER_ID: ${{ secrets.CONOHAVPS_USER_ID }}
      CONOHAVPS_PASSWORD: ${{ secrets.CONOHAVPS_PASSWORD }}
      CONOHAVPS_TENANT_ID: ${{ secrets.CONOHAVPS_TENANT_ID }}
      RUNNER_ADMIN_TOKEN: ${{ secrets.RUNNER_ADMIN_TOKEN }}
      AGE_KEY: ${{ secrets.AGE_KEY }}
```

- このリポジトリのワークフローには、あなたの ConoHa と GitHub の認証情報が渡ります。`@main` で呼ぶと、こちらの変更がそのまま効きます。コミット SHA で固定するか、フォークして自分のリポジトリから呼んでください
- `runner_ref` は、up と down の中で Terraform を取ってくるときの ref です。`uses` の `@` と同じものにしてください

実行は Actions の画面か gh で行います。

```bash
gh workflow run weekly-batch -R "$CALLER"
gh run watch -R "$CALLER"
gh run view --log-failed -R "$CALLER"   # 失敗したとき
```

### up の入力

| 入力 | デフォルト | 内容 |
|---|---|---|
| `age_public_key` | （必須） | state を暗号化する age の公開鍵 |
| `flavor` | `g2l-t-c2m1` | フレーバー名（下の表） |
| `image` | `vmi-ubuntu-26.04-amd64` | イメージ名 |
| `volume_size` | `100` | ブートボリュームの大きさ（GB）。100 / 200 / 500 |
| `install_docker` | `false` | Docker を入れるか |
| `runner_repository` | `suzuna/conoha-github-runner` | Terraform を取ってくるリポジトリ。フォークしたら変える |
| `runner_ref` | `main` | `runner_repository` のブランチ・タグ・コミット |

down の入力は `runner_repository` と `runner_ref` だけで、up と同じ値を渡します。

up の出力 `label` は、そのランナーだけに付くラベルです。build の `runs-on` に渡します。

### フレーバーとイメージ

`flavor` と `image` は名前で指定します（ID は up の中で `scripts/conoha-ids.sh` が引きます）。Linux の主なフレーバーは次のとおりです（2026年12月時点）。

| プラン | `flavor` | コア | メモリ |
|---|---|---|---|
| 1GB | `g2l-t-c2m1` | 2 | 1 GB |
| 2GB | `g2l-t-c3m2` | 3 | 2 GB |
| 4GB | `g2l-t-c4m4` | 4 | 4 GB |
| 8GB | `g2l-t-c6m8` | 6 | 8 GB |
| 12GB | `g2l-t-c6m12` | 6 | 12 GB |
| 16GB | `g2l-t-c8m16` | 8 | 16 GB |
| 24GB | `g2l-t-c8m24` | 8 | 24 GB |
| 32GB | `g2l-t-c12m32` | 12 | 32 GB |

- `g2l-t-` で始まるものを使ってください。同じ大きさの `g2l-p-` は、API でのサーバー作成で拒否されるという報告があります
- 512MB（`g2l-t-c1m512`）は Ubuntu の最低メモリ（1GB）に届かないので使えないと思われます

今使えるフレーバーとイメージの一覧は、このリポジトリを clone してスクリプトで確かめられます。

```bash
export CONOHAVPS_USER_ID=... CONOHAVPS_PASSWORD=... CONOHAVPS_TENANT_ID=...
./scripts/conoha-ids.sh list
```

## 注意

- 呼び出し側のリポジトリは private にしてください。public だと、フォークからの PR で自分のサーバーの上で他人のコードが動きます
- 呼び出し側で write 権限を持つ人は、ワークフローを書き換えれば Secrets を取り出せます。この構成はそれを信頼する前提です
- サーバーは build が終わると消えます。結果は build の中で外部のストレージなどに送ってください
- 再実行は「Re-run all jobs」を使ってください。「Re-run failed jobs」だと up が動かず、build がランナーを24時間待ちます
- 時間課金は1時間単位の切り上げです。数分のジョブでも1時間ぶんかかります
- ランナーは `runner` ユーザーで動き、sudo は使えません。必要なものは build の中でユーザー権限で入れてください（Docker が要るなら `install_docker: true`。docker グループは実質 root です）
- self-hosted でも1ジョブは最大5日、`GITHUB_TOKEN` は最長24時間で失効します

## サーバーが残ったとき

ワークフローを強制キャンセルしたときや、down が失敗したときは、サーバーが残って課金が続きます。残ったものは `gha-<run_id>-<attempt>` という名前で見分けられます。

いちばん簡単なのは、ConoHa のコントロールパネルで、サーバー、ボリューム（`gha-...-boot`）、セキュリティグループの順に消すことです。

Terraform で消す場合は、実行から1日以内（成果物の保存期間）に次のようにします。このリポジトリを clone したフォルダで実行してください。

```bash
gh run download <run_id> -R "$CALLER" -n tfstate-<run_id>-<attempt>
age -d -i key.txt -o terraform/terraform.tfstate tfstate.age
export CONOHAVPS_USER_ID=... CONOHAVPS_PASSWORD=... CONOHAVPS_TENANT_ID=...
cd terraform && terraform init
terraform destroy -var name=gha-<run_id>-<attempt> -var flavor_id=x -var image_id=x \
  -var repo_url=x -var registration_token=x -var 'runner_labels=["x"]'
```

ジョブを処理しないまま消えたランナーの登録は、1日たつと GitHub 側で自動的に消えます。

## フォークして変えるとき

- 呼び出し側の `uses` と、up / down の `runner_repository` をフォーク先に変えてください
- フォーク先が private なら、次の2つも必要です
  - PAT に、フォーク先の Contents の Read-only を足す（up / down が Terraform を checkout するため）
  - フォーク先の Settings → Actions → General → Access で、自分の他のリポジトリからの利用を許可する
- PR と main への push で `check`（terraform fmt / validate、shellcheck、actionlint）が走ります
- Terraform や user_data を変えたら、呼び出し側の `uses` の `@` と `runner_ref` をそのブランチにして、実際に動かして確かめてください

Dependabot は Action と Provider だけを上げます。次は手で上げてください。

| もの | 場所 | いつ |
|---|---|---|
| ランナー本体 | `terraform/variables.tf` の `runner_version` / `runner_sha256` | 新しい版が出てから63日以内（古い版にはジョブが割り当てられなくなる） |
| age | `runner-up.yml` / `runner-down.yml` の `AGE_VERSION` / `AGE_SHA256` | 新しい版が出たら |
| actionlint | `check.yml` の `ACTIONLINT_VERSION` | 新しい版が出たら |

チェックサムは GitHub の Releases API で取れます。

```bash
gh api repos/actions/runner/releases/latest \
  --jq '.tag_name, (.assets[] | select(.name|test("linux-x64-[0-9.]+\\.tar\\.gz$")) | .digest)'
```
