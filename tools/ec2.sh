#!/usr/bin/env bash
# Throw-away NixOS test box on EC2 (DESIGN.md P5, D17, D18, D21, D27-D29).
# Started from the maintainer's machine only; CI never starts instances.
#
#   tools/ec2.sh up              launch the box, open ssh for this machine's IP,
#                                wait until ssh answers, print the region and the
#                                ssh command to log in with (to paste as it is)
#   tools/ec2.sh status          show the box, if there is one
#   tools/ec2.sh ssh [command]   shell (or one command) on the box
#   tools/ec2.sh apply           copy the working tree to the box; run the flake
#                                checks there and, for the tools the example
#                                options enable, their start and their modules
#   tools/ec2.sh down            terminate the box and close ssh again
#   tools/ec2.sh lint FILE...    check config files; needs no AWS access
#
# Select the AWS profile first (AWS_PROFILE, e.g. with `awsprofile`); what the
# AWS config provides, such as the region, is used as is. The rest comes from
# ~/.config/dotfiles-local/ec2.toml (outside the tree, D12): one block per AWS
# account the script may act in. It stops unless the credentials resolve to an
# account with a block, whatever profile or key produced them. Nothing in the
# repo names an account, a key or a file of this machine (D28).
# bootstrap/unix.sh creates the file from
# tools/example-configs/ec2.example.toml, which documents every setting. The key
# pair and the security group are one-time setup (D21) and are not created here.
#
# DRY_RUN_DOTFILES=1 changes nothing, here or on AWS or on the box: the lookups
# still run, and every change is logged on stderr as "dry run: would ..."
# instead. Unset, empty or 0 means a real run; any other value is refused.

set -euo pipefail

# ---- constants -------------------------------------------------------------

# Name tag of the box and its volume; how 'down' finds them.
readonly box_name_tag=fauszt-benedek-dotfiles-box
# The instance states that still bill.
readonly billing_instance_states=pending,running,stopping,stopped
# Publisher of the official NixOS AMIs.
readonly nixos_ami_owner_account_id=427812963091
readonly root_volume_size_gb=20

# Settings of an account block (tools/example-configs/ec2.example.toml) and
# their defaults.
readonly known_setting_names=" key key_file security_group region known_hosts instance_type lifetime_min nixos_release "
readonly required_setting_names="key key_file security_group"
readonly default_known_hosts_file=$HOME/.ssh/known_hosts
readonly default_instance_type=t3.small
readonly default_lifetime_minutes=240
readonly default_nixos_release=26.05

readonly regex_for_aws_account='^[0-9]{12}$'
readonly regex_for_aws_region='^[a-z]+(-[a-z]+)+-[0-9]+$'
readonly regex_for_minutes='^[1-9][0-9]*$'
readonly regex_for_ipv4_address='^[0-9]+(\.[0-9]+){3}$'

repo_root_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
readonly repo_root_dir
readonly local_config_file=${DOTFILES_LOCAL_DIR:-$HOME/.config/dotfiles-local}/ec2.toml

# Set by configure for the selected account: selected_account_id,
# resolved_region, key_pair_name, private_key_file, security_group_name,
# known_hosts_file, instance_type, lifetime_minutes, nixos_release and the array
# ssh_login_options and ssh_options. Set by find_running_box: box_instance_id and box_public_ip.

die() {
  echo "ec2.sh: $*" >&2
  exit 1
}

usage() {
  sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# ---- dry run ---------------------------------------------------------------
# Whatever changes something goes through perform, log_dry_run or is_dry_run, so
# that DRY_RUN_DOTFILES=1 can promise that nothing is changed.

# A typo such as DRY_RUN_DOTFILES=true must not start a real run.
check_dry_run_setting() {
  case ${DRY_RUN_DOTFILES:-} in
    '' | 0 | 1) ;;
    *) die "DRY_RUN_DOTFILES must be 1 (dry run) or 0 or unset (real run), not '$DRY_RUN_DOTFILES'" ;;
  esac
}

is_dry_run() {
  [[ ${DRY_RUN_DOTFILES:-} == 1 ]]
}

log_dry_run() {
  echo "dry run: would $*" >&2
}

# Runs a command that changes something, or in a dry run only logs it. Its
# output is empty in a dry run.
perform() {
  if is_dry_run; then
    printf 'dry run: would run:' >&2
    printf ' %q' "$@" >&2
    printf '\n' >&2
  else
    "$@"
  fi
}

# A leading ~ means the home directory.
expand_home() {
  printf '%s' "${1/#\~/$HOME}"
}

# ---- config ----------------------------------------------------------------
# Restricted TOML (D22, D26): [<account id>] headers, one-line `key = "string"`
# or `key = number` entries, whole-line # comments. No trailing comments.
#
# A parsed file is the list configured_account_ids (" id id ", the allowlist)
# and one variable account_setting_<id>_<setting name> per setting. Bash 3.2
# (macOS) has no associative arrays.

# Value of setting $2 of account $1, or $3 (default: empty) if it is not set.
setting() {
  local account_id=$1 setting_name=$2 default_value=${3:-} variable_name
  variable_name=account_setting_${account_id}_$setting_name
  printf '%s' "${!variable_name:-$default_value}"
}

clear_config() {
  local variable_name
  for variable_name in $(compgen -v account_setting_); do unset "$variable_name"; done
  configured_account_ids=" "
}

# Stores one entry of account block $1. $2 ("file:line") is for messages.
store_setting() {
  local account_id=$1 source_location=$2 setting_name=$3 raw_value=$4
  local parsed_value variable_name
  local regex_for_quoted_string='^"([^"\\]*)"$'
  local regex_for_number='^[0-9]+$'
  [[ -n $account_id ]] || die "$source_location: setting outside an account block"
  [[ $known_setting_names == *" $setting_name "* ]] || die "$source_location: unknown setting '$setting_name'"

  if [[ $raw_value =~ $regex_for_quoted_string ]]; then
    parsed_value=${BASH_REMATCH[1]}
  elif [[ $raw_value =~ $regex_for_number ]]; then
    parsed_value=$raw_value
  else
    die "$source_location: the value of '$setting_name' must be a \"string\" or a number (no trailing comments)"
  fi

  variable_name=account_setting_${account_id}_$setting_name
  [[ -z ${!variable_name+x} ]] || die "$source_location: '$setting_name' is set twice in one block"
  printf -v "$variable_name" '%s' "$parsed_value"
}

# Reads file $1 into configured_account_ids and the account_setting_ variables.
parse_config() {
  local config_path=$1 config_line line_number=0 current_account_id=''
  local regex_for_blank_or_comment_line='^[[:space:]]*(#.*)?$'
  local regex_for_account_block_header='^\[([0-9]{12})\][[:space:]]*$'
  local regex_for_setting_line='^([a-z_]+)[[:space:]]*=[[:space:]]*(.*[^[:space:]])[[:space:]]*$'

  [[ -r $config_path ]] || die "cannot read $config_path"
  clear_config
  while IFS= read -r config_line || [[ -n $config_line ]]; do
    line_number=$((line_number + 1))
    config_line=${config_line%$'\r'}
    if [[ $config_line =~ $regex_for_blank_or_comment_line ]]; then
      continue
    elif [[ $config_line =~ $regex_for_account_block_header ]]; then
      current_account_id=${BASH_REMATCH[1]}
      [[ $configured_account_ids != *" $current_account_id "* ]] || die "$config_path:$line_number: an account block appears twice"
      configured_account_ids+="$current_account_id "
    elif [[ $config_line =~ $regex_for_setting_line ]]; then
      store_setting "$current_account_id" "$config_path:$line_number" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    else
      die "$config_path:$line_number: not restricted TOML (account block header, key = value, or whole-line comment)"
    fi
  done <"$config_path"
}

# Checks the block of account $1. $2 names the block in messages, never the id.
validate_account() {
  local account_id=$1 block_label=$2 setting_name setting_value
  for setting_name in $required_setting_names; do
    [[ -n $(setting "$account_id" "$setting_name") ]] || die "$block_label: '$setting_name' is missing"
  done
  setting_value=$(setting "$account_id" region)
  [[ -z $setting_value || $setting_value =~ $regex_for_aws_region ]] || die "$block_label: 'region' is not an AWS region name"
  setting_value=$(setting "$account_id" lifetime_min)
  [[ -z $setting_value || $setting_value =~ $regex_for_minutes ]] || die "$block_label: 'lifetime_min' must be a number of minutes"
}

# ---- account ---------------------------------------------------------------

# Without a config there is nothing to act on. It is created by the bootstrap,
# from the example, and edited by hand.
require_config() {
  [[ -f $local_config_file ]] ||
    die "no $local_config_file; run bootstrap/unix.sh ec2 to create it from the example"
}

# Sets selected_account_id to the account the credentials resolve to, and stops
# unless the config has a block for it. The id is never printed, so it does not
# end up in logs or pasted output. STS needs no region, and a stray one in the
# environment breaks the call, so it runs without.
select_account() {
  local sts_output
  sts_output=$(env -u AWS_REGION -u AWS_DEFAULT_REGION \
    aws sts get-caller-identity --query Account --output text 2>&1) ||
    die "cannot identify the AWS account (AWS_PROFILE=$AWS_PROFILE); log in first: $sts_output"
  [[ $sts_output =~ $regex_for_aws_account ]] || die "unexpected answer from STS"
  [[ $configured_account_ids == *" $sts_output "* ]] ||
    die "the AWS account of AWS_PROFILE=$AWS_PROFILE has no block in $local_config_file"
  selected_account_id=$sts_output
}

# Sets resolved_region: the block, then the AWS CLI's own order (AWS_REGION,
# AWS_DEFAULT_REGION, the profile). `aws configure get` only reads the files,
# so the environment is applied here.
resolve_region() {
  resolved_region=$(setting "$selected_account_id" region)
  resolved_region=${resolved_region:-${AWS_REGION:-${AWS_DEFAULT_REGION:-}}}
  if [[ -z $resolved_region ]]; then
    resolved_region=$(aws configure get region 2>/dev/null || true)
  fi
  [[ -n $resolved_region ]] || die "no region: set one in the account block, in AWS_REGION, or in the AWS profile"
  [[ $resolved_region =~ $regex_for_aws_region ]] || die "'$resolved_region' is not an AWS region name"
}

load_settings() {
  validate_account "$selected_account_id" "the block of this account in $local_config_file"
  resolve_region
  key_pair_name=$(setting "$selected_account_id" key)
  security_group_name=$(setting "$selected_account_id" security_group)
  private_key_file=$(expand_home "$(setting "$selected_account_id" key_file)")
  known_hosts_file=$(expand_home "$(setting "$selected_account_id" known_hosts "$default_known_hosts_file")")
  instance_type=$(setting "$selected_account_id" instance_type "$default_instance_type")
  lifetime_minutes=$(setting "$selected_account_id" lifetime_min "$default_lifetime_minutes")
  nixos_release=$(setting "$selected_account_id" nixos_release "$default_nixos_release")
  [[ -f $private_key_file ]] || die "private key $private_key_file not found (one-time setup, D21)"
}

# The host key is trusted on first use and kept in plain text under the
# instance id (see ssh_box), so that forget_host_key can find it again.
#
# ssh_login_options are what a person pastes into a terminal as well (see
# print_ssh_command); ssh_options add what only a script wants: never ask a
# question, and give up on an address that does not answer.
set_ssh_options() {
  ssh_login_options=(
    -i "$private_key_file" -o IdentitiesOnly=yes
    -o UserKnownHostsFile="$known_hosts_file" -o StrictHostKeyChecking=accept-new
    -o CheckHostIP=no -o HashKnownHosts=no -o ServerAliveInterval=15
  )
  ssh_options=("${ssh_login_options[@]}" -o BatchMode=yes -o ConnectTimeout=5)
}

configure() {
  require_config
  [[ -n ${AWS_PROFILE:-} ]] || die "AWS_PROFILE is not set; select the profile first (for example: awsprofile <name>)"
  command -v aws >/dev/null || die "aws CLI not found"

  parse_config "$local_config_file"
  [[ $configured_account_ids != " " ]] || die "$local_config_file has no account block"
  select_account
  load_settings
  set_ssh_options

  export AWS_REGION=$resolved_region AWS_PAGER=
}

# ---- AWS lookups -----------------------------------------------------------

# Prints the id of the security group of the one-time setup (D21). Its absence
# means the wrong account or region, or that the setup was not done.
group_id() {
  aws ec2 describe-security-groups --group-names "$security_group_name" \
    --query 'SecurityGroups[0].GroupId' --output text ||
    die "security group $security_group_name not found in $resolved_region"
}

# Newest official NixOS AMI of the release.
latest_ami() {
  local ami_id
  ami_id=$(aws ec2 describe-images --owners "$nixos_ami_owner_account_id" \
    --filters "Name=name,Values=nixos/$nixos_release.*-x86_64-linux" "Name=state,Values=available" \
    --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text)
  [[ $ami_id == ami-* ]] || die "no NixOS $nixos_release AMI found"
  printf '%s' "$ami_id"
}

# Prints the JMESPath query $2 over the box in the states $1 (comma separated).
describe_box() {
  local instance_states=$1 jmespath_query=$2
  aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$box_name_tag" "Name=instance-state-name,Values=$instance_states" \
    --query "$jmespath_query" --output text
}

# Instance ids of the box in any state that still bills.
box_ids() {
  describe_box "$billing_instance_states" 'Reservations[].Instances[].InstanceId'
}

# Sets box_instance_id and box_public_ip to the running box.
find_running_box() {
  local instance_row
  instance_row=$(describe_box running 'Reservations[0].Instances[0].[InstanceId,PublicIpAddress]')
  read -r box_instance_id box_public_ip <<<"$instance_row"
  [[ ${box_public_ip:-} =~ $regex_for_ipv4_address ]] || die "no running box (tools/ec2.sh up)"
}

# ---- ssh access ------------------------------------------------------------
# The security group has no inbound rules at rest. Port 22 is open for the
# current public IP only while a box exists, and 3389 never is (P5).

current_ip() {
  local public_ip
  public_ip=$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]') ||
    die "could not determine the public IP"
  [[ $public_ip =~ $regex_for_ipv4_address ]] || die "could not determine the public IP"
  printf '%s' "$public_ip"
}

# Removes every inbound rule.
close_ssh() {
  local security_group_id inbound_rules_json
  security_group_id=$(group_id)
  inbound_rules_json=$(aws ec2 describe-security-groups --group-ids "$security_group_id" \
    --query 'SecurityGroups[0].IpPermissions' --output json)
  if [[ $inbound_rules_json != '[]' ]]; then
    perform aws ec2 revoke-security-group-ingress --group-id "$security_group_id" --ip-permissions "$inbound_rules_json" >/dev/null
  fi
}

# Allows ssh from the current IP and from nowhere else, replacing any rule of
# an earlier IP.
open_ssh() {
  local security_group_id public_ip
  security_group_id=$(group_id)
  public_ip=$(current_ip)
  close_ssh
  perform aws ec2 authorize-security-group-ingress --group-id "$security_group_id" \
    --protocol tcp --port 22 --cidr "$public_ip/32" >/dev/null
}

# NixOS AMIs let root log in with the key pair. The host key is remembered under
# the instance id, not the address, which other boxes reuse. That also makes a
# shared known hosts file safe: entries are only added, and removed again for
# this id by 'down'.
ssh_box() {
  find_running_box
  if is_dry_run; then
    log_dry_run "run on root@$box_public_ip: ${*:-a login shell}"
    return 0
  fi
  # ssh adds the host key to the file, but does not create its directory.
  (umask 077 && mkdir -p "$(dirname "$known_hosts_file")")
  # shellcheck disable=SC2029 # the command is meant to expand locally
  ssh "${ssh_options[@]}" -o HostKeyAlias="$box_instance_id" "root@$box_public_ip" "$@"
}

# Prints the ssh command that logs in to the box found by find_running_box, quoted
# so that it can be pasted into a terminal as it is.
print_ssh_command() {
  local ssh_command_line
  ssh_command_line=$(printf '%q ' ssh "${ssh_login_options[@]}" -o HostKeyAlias="$box_instance_id" "root@$box_public_ip")
  echo "${ssh_command_line% }"
}

# A subshell, so that 'no running box' (a die) while the instance is still
# coming up is one more try and not the end of 'up'.
wait_for_ssh() {
  local _
  for _ in $(seq 1 60); do
    if (ssh_box true) 2>/dev/null; then
      return 0
    fi
    sleep 5
  done
  die "ssh did not answer within 5 minutes; inspect with 'status', clean up with 'down'"
}

# Drops the lines of the known hosts file whose first field is the instance id
# $1 and nothing else. The file is rewritten in place, so its mode and links
# stay, and only if there was such a line; no backup file is made.
forget_host_key() {
  local instance_id=$1 kept_lines_file
  [[ -f $known_hosts_file ]] || return 0
  awk -v instance_id="$instance_id" '$1 == instance_id { found = 1 } END { exit !found }' "$known_hosts_file" ||
    return 0
  if is_dry_run; then
    log_dry_run "remove the host key lines of $instance_id from $known_hosts_file"
    return 0
  fi
  kept_lines_file=$(mktemp)
  awk -v instance_id="$instance_id" '$1 != instance_id' "$known_hosts_file" >"$kept_lines_file"
  cat "$kept_lines_file" >"$known_hosts_file"
  rm -f "$kept_lines_file"
}

# ---- commands --------------------------------------------------------------

# Prints the id of the new instance (nothing in a dry run).
launch_box() {
  local security_group_id=$1 ami_id=$2 user_data_script
  # Safety net against forgetting the box (D18): the OS powers off after the
  # lifetime, and a shutdown terminates the instance.
  user_data_script=$(printf '#!/bin/sh\nshutdown -h +%s\n' "$lifetime_minutes")

  # Burstable types run in "standard" mode so CPU credits can never be billed.
  # (Expanded as below because bash 3.2 rejects an empty array under set -u.)
  local credit_options=()
  if [[ $instance_type == t* ]]; then
    credit_options=(--credit-specification CpuCredits=standard)
  fi

  perform aws ec2 run-instances \
    --image-id "$ami_id" --instance-type "$instance_type" --key-name "$key_pair_name" \
    --security-group-ids "$security_group_id" \
    --instance-initiated-shutdown-behavior terminate \
    --block-device-mappings "DeviceName=/dev/xvda,Ebs={VolumeSize=$root_volume_size_gb,VolumeType=gp3,DeleteOnTermination=true}" \
    --metadata-options HttpTokens=required,HttpEndpoint=enabled \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$box_name_tag}]" \
    "ResourceType=volume,Tags=[{Key=Name,Value=$box_name_tag}]" \
    --user-data "$user_data_script" \
    ${credit_options[@]+"${credit_options[@]}"} \
    --query 'Instances[0].InstanceId' --output text
}

cmd_up() {
  local existing_box_ids security_group_id ami_id instance_id
  existing_box_ids=$(box_ids)
  [[ -z $existing_box_ids ]] || die "a box already exists (status); run 'down' first"
  security_group_id=$(group_id)
  ami_id=$(latest_ami)
  # Fail before anything is opened if the key pair is missing in this account.
  aws ec2 describe-key-pairs --key-names "$key_pair_name" >/dev/null 2>&1 ||
    die "key pair $key_pair_name not found in $resolved_region"

  open_ssh
  # No box, no open port: ssh is closed again if the launch is refused.
  instance_id=$(launch_box "$security_group_id" "$ami_id") || {
    close_ssh
    die "no box was launched; ssh is closed again"
  }
  if is_dry_run; then
    log_dry_run "wait until the instance runs and answers on ssh"
    return 0
  fi
  echo "launched $instance_id ($instance_type, $ami_id) in $resolved_region; terminates itself after $lifetime_minutes minutes"

  aws ec2 wait instance-running --instance-ids "$instance_id"
  wait_for_ssh
  find_running_box
  echo "ready; ssh is open for this machine's IP only (if that changes, '$0 ssh' opens it again). Log in with:"
  print_ssh_command
}

cmd_status() {
  local box_rows
  box_rows=$(describe_box "$billing_instance_states" \
    'Reservations[].Instances[].[InstanceId,State.Name,InstanceType,PublicIpAddress,LaunchTime]')
  echo "${box_rows:-no box}"
}

cmd_ssh() {
  find_running_box # without a box there is nothing to open ssh for
  open_ssh         # the public IP may have changed since 'up'
  ssh_box "$@"
}

# NUL-separated paths of the working tree (D10), relative to the repo: tracked
# and untracked-but-not-ignored files, without those deleted from the tree but
# still in the index.
working_tree_files() {
  local relative_path
  git -C "$repo_root_dir" ls-files -z --cached --others --exclude-standard |
    while IFS= read -r -d '' relative_path; do
      if [[ -e $repo_root_dir/$relative_path || -L $repo_root_dir/$relative_path ]]; then
        printf '%s\0' "$relative_path"
      fi
    done
}

send_working_tree() (
  cd "$repo_root_dir"
  if is_dry_run; then
    find_running_box
    log_dry_run "copy $(working_tree_files | tr -cd '\0' | wc -c | tr -d '[:space:]') files of the working tree to root@$box_public_ip"
    return 0
  fi
  working_tree_files | COPYFILE_DISABLE=1 tar --null -T - -cf - |
    ssh_box 'rm -rf dotfiles && mkdir dotfiles && tar -C dotfiles -xf -'
)

# The script run on the box by apply, for its bash.
remote_check_script() {
  cat <<'EOF'
cd dotfiles
export NIX_CONFIG='experimental-features = nix-command flakes'
nix flake check --all-systems --print-build-logs
nix eval --json --apply 'f: f { }' .#lib.mkOptions

# What a tool's options enable is tried for real, as far as the box allows.
if [ "$(nix eval --json .#lib.testOptions.neovim.enable)" = true ]; then
  echo 'neovim: start of the standalone package'
  neovim_package=$(nix build --no-link --print-out-paths .#default)
  NVIM=$neovim_package/bin/nvim nvim/tests/start.sh full
  echo 'neovim: home-manager activation (of the box'"'"'s root user)'
  home_generation=$(nix build --no-link --print-out-paths .#homeConfigurations.test.activationPackage)
  "$home_generation/activate"
  test -e "$HOME/.config/nvim/init.lua"
  # The box runs an AMI's system, not one of this flake: the NixOS module is
  # built, not switched to.
  echo 'neovim: NixOS module (system path only)'
  system_path=$(nix build --no-link --print-out-paths .#nixosConfigurations.test.config.environment.systemPath)
  test -x "$system_path/bin/nvim"
fi
echo 'all checks passed'
EOF
}

# What "applying" is: the working tree goes to the box (nothing of this
# machine's local files does, D12), the checks CI runs are run there (D26), and
# so are the modules of the tools that tools/example-configs/options.example.toml
# enables, which is what the flake's test configurations use.
cmd_apply() {
  find_running_box # without a box there is nothing to open ssh for
  open_ssh
  send_working_tree
  if is_dry_run; then
    log_dry_run "run these checks on the box, with bash -se:"
    remote_check_script | sed 's/^/  /' >&2
  else
    remote_check_script | ssh_box bash -se
  fi
}

cmd_down() {
  local live_box_ids_text live_box_ids instance_id
  live_box_ids_text=$(box_ids)
  read -ra live_box_ids <<<"$live_box_ids_text"
  if [[ ${#live_box_ids[@]} -gt 0 ]]; then
    perform aws ec2 terminate-instances --instance-ids "${live_box_ids[@]}" >/dev/null
    perform aws ec2 wait instance-terminated --instance-ids "${live_box_ids[@]}"
    is_dry_run || echo "terminated ${live_box_ids[*]}"
    for instance_id in "${live_box_ids[@]}"; do forget_host_key "$instance_id"; done
  else
    echo "no box"
  fi
  close_ssh
}

# Checks config files against the rules the script applies at run time, without
# AWS access. CI runs it on the example.
cmd_lint() {
  [[ $# -gt 0 ]] || die "usage: ec2.sh lint FILE..."
  local config_path account_id block_number
  for config_path in "$@"; do
    parse_config "$config_path"
    [[ $configured_account_ids != " " ]] || die "$config_path: no account block"
    block_number=0
    for account_id in $configured_account_ids; do
      block_number=$((block_number + 1))
      validate_account "$account_id" "$config_path: block $block_number"
    done
    echo "ok: $config_path ($block_number account blocks)"
  done
}

main() {
  check_dry_run_setting
  case ${1:-} in
    -h | --help | help | '') usage ;;
    lint)
      shift
      cmd_lint "$@"
      ;;
    up | status | ssh | apply | down)
      local subcommand=$1
      shift
      [[ $subcommand == ssh || $# -eq 0 ]] || die "'$subcommand' takes no arguments (see --help)"
      configure
      "cmd_$subcommand" "$@"
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
}

main "$@"
