#!/usr/bin/env bats

# Each Bats test deliberately gets its own exported fixture state.
# shellcheck disable=SC2030,SC2031

setup() {
  bats_require_minimum_version 1.5.0
  export SELF_UPDATE_TEST_ROOT="${BATS_TEST_TMPDIR}/dotfiles"
  export UPDATE_CALLS="${BATS_TEST_TMPDIR}/calls"
  export CODEX_VERSION_JSON='{"cliVersion":"0.163.0","managedCodexVersion":"0.163.0","appServerVersion":"0.163.0"}'
  export CODEX_QUERY_EXIT=0 CODEX_UPDATE_EXIT=0 PLANNOTATOR_UPDATE_EXIT=0 DOCKER_INFO_EXIT=0
  export PLANNOTATOR_LATEST=''
  unset GIT_HTTP_LOW_SPEED_LIMIT GIT_HTTP_LOW_SPEED_TIME
  unset PROXY_SOCKS5 http_proxy https_proxy all_proxy
  # a temp folder of its own, so a file of the run left behind is seen
  export TMPDIR="${BATS_TEST_TMPDIR}/tmp"
  mkdir -p "${TMPDIR}"
  export HOME="${BATS_TEST_TMPDIR}/home"
  mkdir -p "${HOME}/.local/bin"
  export SHELL=/bin/bash SCUTIL_HOST=test-host UNAME_HOST=Mac
  unset ZSH
  # A live daemon socket, linked from CODEX_HOME into a short directory the way Codex does it:
  # BATS_TEST_TMPDIR is too long for a Unix socket path on macOS (104 bytes).
  export CODEX_HOME="${BATS_TEST_TMPDIR}/codex"
  CODEX_SOCKET_DIR=$(mktemp -d /tmp/codex-test.XXXXXX)
  mkdir -p "${CODEX_HOME}/app-server-control"
  perl -MIO::Socket::UNIX -e 'IO::Socket::UNIX->new(Local => $ARGV[0], Listen => 1) or die "$!\n"' \
    "${CODEX_SOCKET_DIR}/sock"
  ln -s "${CODEX_SOCKET_DIR}/sock" "${CODEX_HOME}/app-server-control/app-server-control.sock"
  local commands="${BATS_TEST_TMPDIR}/commands"
  mkdir -p "${commands}" "${SELF_UPDATE_TEST_ROOT}/bin" "${SELF_UPDATE_TEST_ROOT}/toolset"
  touch "${UPDATE_CALLS}"

  # Run the real script with only its root redirected to a disposable fixture.
  # Expand the fixture root in the child script, not while generating it.
  # shellcheck disable=SC2016
  sed 's|^root=.*|root="${SELF_UPDATE_TEST_ROOT}"|' \
    "${BATS_TEST_DIRNAME}/../bin/self-update" >"${SELF_UPDATE_TEST_ROOT}/bin/self-update"
  mkdir -p "${SELF_UPDATE_TEST_ROOT}/bin/lib"
  ln -s "${BATS_TEST_DIRNAME}/../bin/lib/plannotator" "${SELF_UPDATE_TEST_ROOT}/bin/lib/plannotator"
  ln -s "$(command -v jq)" "${commands}/jq"
  cat >"${commands}/stub" <<'SH'
#!/bin/bash
name=${0##*/}
echo "${name} $*" >>"${UPDATE_CALLS}"
if [ -n "${http_proxy-}${https_proxy-}${all_proxy-}" ]; then
  printf '%s %s %s %s\n' "${name}" "${http_proxy-}" "${https_proxy-}" "${all_proxy-}" >>"${UPDATE_CALLS}.proxy"
fi
if [ -n "${HOMEBREW_BUNDLE_INSTALL_CLEANUP-}${HOMEBREW_BUNDLE_FORCE_INSTALL_CLEANUP-}" ]; then
  echo "${name}: cleanup requested by the environment" >>"${UPDATE_CALLS}"
fi
case "${name} $*" in
  'codex app-server daemon version')
    echo "${CODEX_VERSION_JSON}"
    exit "${CODEX_QUERY_EXIT}"
    ;;
  'codex app-server daemon update --from-cli --yes') exit "${CODEX_UPDATE_EXIT}" ;;
  'curl -fsSL -C - '*)
    printf '  %% Total    %% Received %% Xferd  Average Speed   Time    Time     Time  Current\n' >&2
    printf '                                 Dload  Upload   Total   Spent    Left  Speed\n' >&2
    printf '\r  0     0    0     0    0     0      0      0 --:--:--  0:00:24 --:--:--     0' >&2
    printf '\r  0 66.4M    0  335k    0     0  11976      0  1:37:00  0:00:28  1:36:32 97049\n' >&2
    exit "${CURL_TEST_EXIT:-0}"
    ;;
  'plannotator update')
    echo "plannotator: git ${GIT_HTTP_LOW_SPEED_LIMIT-} ${GIT_HTTP_LOW_SPEED_TIME-}" >>"${UPDATE_CALLS}"
    if [ -n "${PLANNOTATOR_LATEST}" ]; then
      echo "Plannotator ${PLANNOTATOR_LATEST} is available (you have 0.28.44)."
      if [ -n "${PLANNOTATOR_TEST_DOWNLOAD-}" ]; then
        if [ -t 2 ]; then stty cols "${METER_COLS:-64}" </dev/tty; fi
        url="https://github.com/backnotprop/plannotator/releases/download/v${PLANNOTATOR_LATEST}/plannotator-darwin-arm64"
        curl -fsSLI -o /dev/null "${url}.tar.xz"
        curl -fsSL -o checksum "${url}.sha256"
        curl -fsSL -C - -o "partial file" "${url}.tar.xz" 2>/dev/null || exit $?
      fi
      echo "Updated to ${PLANNOTATOR_LATEST}."
    else
      echo 'Plannotator 0.28.44 is installed. Up to date (checked just now).'
    fi
    exit "${PLANNOTATOR_UPDATE_EXIT}"
    ;;
  'git -C '*' status --porcelain')
    # the tree turns dirty from the GIT_DIRTY_FROM-th check on: 1 is the start, 2 the end
    checks=$(($(cat "${UPDATE_CALLS}.status" 2>/dev/null || echo 0) + 1))
    echo "${checks}" >"${UPDATE_CALLS}.status"
    if [ "${checks}" -ge "${GIT_DIRTY_FROM:-0}" ] && [ "${GIT_DIRTY_FROM:-0}" -gt 0 ]; then
      echo ' M bin/self-update'
    fi
    ;;
  'docker images '*) echo 'example/image:latest' ;;
  'docker info') exit "${DOCKER_INFO_EXIT}" ;;
  'scutil --get LocalHostName')
    [ -n "${SCUTIL_HOST}" ] || exit 1
    echo "${SCUTIL_HOST}"
    ;;
  'uname -n') echo "${UNAME_HOST}" ;;
esac
SH
  chmod +x "${commands}/stub"
  local command
  for command in git git_config brew mas docker codex scutil uname curl; do
    ln -s stub "${commands}/${command}"
  done
  ln -s "${commands}/stub" "${HOME}/.local/bin/plannotator"
  ln -s "${commands}/stub" "${SELF_UPDATE_TEST_ROOT}/toolset/Apps"
  ln -s "${commands}/stub" "${SELF_UPDATE_TEST_ROOT}/bin/unquarantine"
  # Exclude real package managers and optional tools (especially Go's cleanup).
  export PATH="${commands}:${HOME}/.local/bin:/usr/bin:/bin"
}

teardown() {
  rm -rf "${CODEX_SOCKET_DIR}"
}

run_update() {
  run /bin/bash "${SELF_UPDATE_TEST_ROOT}/bin/self-update" "$@"
}

@test "all checks Plannotator and syncs Codex after brew, last" {
  export CODEX_VERSION_JSON='{"cliVersion":"0.163.0","managedCodexVersion":"0.162.1","appServerVersion":"0.162.1"}'
  run_update all
  [ "${status}" -eq 0 ]
  grep -q '^plannotator update$' "${UPDATE_CALLS}"
  grep -q '^codex app-server daemon update --from-cli --yes$' "${UPDATE_CALLS}"
  local brew_line plannotator_line codex_line
  brew_line=$(grep -n '^brew doctor' "${UPDATE_CALLS}" | cut -d: -f1)
  plannotator_line=$(grep -n '^plannotator update$' "${UPDATE_CALLS}" | cut -d: -f1)
  codex_line=$(grep -n '^codex app-server daemon version$' "${UPDATE_CALLS}" | cut -d: -f1)
  [ "${brew_line}" -lt "${plannotator_line}" ]
  [ "${plannotator_line}" -lt "${codex_line}" ]
  # the last step; only the end-of-run git check and reset come after it
  [ "$(grep -v '^git ' "${UPDATE_CALLS}" | tail -n 1)" = 'codex app-server daemon update --from-cli --yes' ]
}

@test "matching Codex versions do not restart or pin the daemon" {
  run_update codex
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'up to date'* ]]
  run ! grep -q '^codex app-server daemon update' "${UPDATE_CALLS}"
  run ! grep -q '^brew ' "${UPDATE_CALLS}"
}

@test "an old running process is refreshed even when the package matches" {
  export CODEX_VERSION_JSON='{"cliVersion":"0.163.0","managedCodexVersion":"0.163.0","appServerVersion":"0.162.1"}'
  run_update codex
  [ "${status}" -eq 0 ]
  grep -q '^codex app-server daemon update --from-cli --yes$' "${UPDATE_CALLS}"
}

@test "an old package is refreshed even when the running process matches" {
  export CODEX_VERSION_JSON='{"cliVersion":"0.163.0","managedCodexVersion":"0.162.1","appServerVersion":"0.163.0"}'
  run_update codex
  [ "${status}" -eq 0 ]
  grep -q '^codex app-server daemon update --from-cli --yes$' "${UPDATE_CALLS}"
}

@test "a stopped daemon is skipped without asking it, even in strict mode" {
  # a reboot empties /tmp and leaves the link dangling; a daemon never installed has no link
  rm -rf "${CODEX_SOCKET_DIR}"
  run_update all
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'Codex daemon is not running; skipping'* ]]
  run ! grep -q '^codex ' "${UPDATE_CALLS}"
  rm "${CODEX_HOME}/app-server-control/app-server-control.sock"
  run_update codex
  [ "${status}" -eq 0 ]
  run ! grep -q '^codex ' "${UPDATE_CALLS}"
}

@test "a null app-server version in the response is left alone" {
  export CODEX_VERSION_JSON='{"cliVersion":"0.163.0","managedCodexVersion":"0.163.0","appServerVersion":null}'
  run_update codex
  [ "${status}" -eq 0 ]
  run ! grep -q '^codex app-server daemon update' "${UPDATE_CALLS}"
}

@test "an old package with a null app-server version is updated" {
  export CODEX_VERSION_JSON='{"cliVersion":"0.163.0","managedCodexVersion":"0.162.1","appServerVersion":null}'
  run_update codex
  [ "${status}" -eq 0 ]
  grep -q '^codex app-server daemon update --from-cli --yes$' "${UPDATE_CALLS}"
}

@test "a response without a package is not installed" {
  export CODEX_VERSION_JSON='{"cliVersion":"0.163.0","managedCodexVersion":null,"appServerVersion":null}'
  run_update codex
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'not installed'* ]]
  run ! grep -q '^codex app-server daemon update' "${UPDATE_CALLS}"
}

@test "brew steps are quiet by default, except the live output of brew bundle" {
  run_update brew
  [ "${status}" -eq 0 ]
  grep -q '^brew bundle --file=.* --verbose --upgrade' "${UPDATE_CALLS}"
  grep -q '^brew doctor$' "${UPDATE_CALLS}"
  run ! grep -q -- '--verbose' <(grep -v '^brew bundle ' "${UPDATE_CALLS}")
}

@test "--proxy sends only Homebrew through PROXY_SOCKS5 during all" {
  export PROXY_SOCKS5='socks5h://proxy.example:1080'
  run_update --proxy all
  [ "${status}" -eq 0 ]
  echo 'brew "git"' >"${SELF_UPDATE_TEST_ROOT}/toolset/test-host.Brewfile"
  run_update -k --proxy -v all
  [ "${status}" -eq 0 ]
  [ "$(sort -u "${UPDATE_CALLS}.proxy")" = "brew ${PROXY_SOCKS5} ${PROXY_SOCKS5} ${PROXY_SOCKS5}" ]
  [ "$(wc -l <"${UPDATE_CALLS}.proxy")" -eq "$(grep -c '^brew ' "${UPDATE_CALLS}")" ]
}

@test "without the flag Homebrew keeps the caller's proxy settings" {
  export PROXY_SOCKS5='socks5h://proxy.example:1080'
  run_update brew
  [ "${status}" -eq 0 ]
  [ ! -e "${UPDATE_CALLS}.proxy" ]
  export https_proxy='http://ambient.example:3128'
  run_update brew
  [ "${status}" -eq 0 ]
  grep -Fxq "brew  ${https_proxy} " "${UPDATE_CALLS}.proxy"
}

@test "only a requested Homebrew step requires a configured proxy" {
  run_update --proxy docker
  [ "${status}" -eq 0 ]
  run_update --proxy brew
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'PROXY_SOCKS5'* ]]
  run ! grep -q '^brew ' "${UPDATE_CALLS}"
}

@test "a missing proxy fails the run before its first step" {
  run_update --proxy all
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'PROXY_SOCKS5'* ]]
  # only the host lookup and the clean-tree check come before it
  run ! grep -Eqv '^(scutil |git .* status --porcelain$)' "${UPDATE_CALLS}"
}

@test "--verbose reaches every brew step and combines with --keep-going" {
  local flags
  for flags in '-v' '--verbose' '-k -v' '-v -k'; do
    : >"${UPDATE_CALLS}"
    # shellcheck disable=SC2086 # the flags are split on purpose
    run_update ${flags} brew
    [ "${status}" -eq 0 ]
    [[ "${output}" != *'unknown type'* ]]
    grep -q '^brew bundle --file=.* --verbose --upgrade' "${UPDATE_CALLS}"
    grep -q '^brew cu .* --verbose$' "${UPDATE_CALLS}"
    grep -q '^brew doctor --verbose$' "${UPDATE_CALLS}"
  done
}

@test "the LocalHostName Brewfile is installed with cleanup, whatever uname says" {
  mkdir -p "${SELF_UPDATE_TEST_ROOT}/toolset"
  echo 'brew "git"' >"${SELF_UPDATE_TEST_ROOT}/toolset/test-host.Brewfile"
  run_update brew
  [ "${status}" -eq 0 ]
  grep -q '^brew bundle --file=.*/toolset/test-host.Brewfile --verbose --upgrade --force --force-cleanup$' "${UPDATE_CALLS}"
}

@test "without scutil the host comes from uname" {
  mkdir -p "${SELF_UPDATE_TEST_ROOT}/toolset"
  echo 'brew "git"' >"${SELF_UPDATE_TEST_ROOT}/toolset/linux-box.Brewfile"
  export SCUTIL_HOST='' UNAME_HOST=linux-box.local
  run_update brew
  [ "${status}" -eq 0 ]
  grep -q '^brew bundle --file=.*/toolset/linux-box.Brewfile .*--force-cleanup$' "${UPDATE_CALLS}"
}

@test "without a host Brewfile nothing is cleaned up" {
  # the common Brewfile is a minimum: cleaning up to it once uninstalled every app
  mkdir -p "${SELF_UPDATE_TEST_ROOT}/toolset"
  touch "${SELF_UPDATE_TEST_ROOT}/toolset/test-host.Brewfile" # empty counts as missing
  export HOMEBREW_BUNDLE_INSTALL_CLEANUP=1 HOMEBREW_BUNDLE_FORCE_INSTALL_CLEANUP=1
  run_update brew
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"no Brewfile for host 'test-host'"* ]]
  grep -q '^brew bundle --file=.*/toolset/Brewfile --verbose --upgrade --force$' "${UPDATE_CALLS}"
  run ! grep -q -- '^brew bundle.*cleanup' "${UPDATE_CALLS}"
  # the environment reaches other steps but not the common bundle
  grep -A1 '^brew bundle' "${UPDATE_CALLS}" >"${BATS_TEST_TMPDIR}/bundle"
  run ! grep -q 'cleanup requested' "${BATS_TEST_TMPDIR}/bundle"
}

@test "a clean run resets the tree at the end" {
  run_update docker
  [ "${status}" -eq 0 ]
  [ "$(tail -n 1 "${UPDATE_CALLS}")" = 'git reset --hard' ]
}

@test "local changes stop the run before any step" {
  export GIT_DIRTY_FROM=1
  run_update docker
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'commit or stash them first'* ]]
  run ! grep -Eq '^(docker|git reset)' "${UPDATE_CALLS}"
}

@test "changes made during the run fail it instead of being reset" {
  export GIT_DIRTY_FROM=2 PLANNOTATOR_UPDATE_EXIT=1
  run_update --keep-going docker plannotator
  [ "${status}" -eq 1 ]
  grep -q '^docker pull' "${UPDATE_CALLS}"
  [[ "${output}" == *'finished with failures:'*'plannotator_update'*'M bin/self-update'*'appeared during the run, so nothing was reset'* ]]
  [[ "${output}" != *'source '* ]]
  run ! grep -q '^git reset' "${UPDATE_CALLS}"
}

@test "missing optional executables are skipped" {
  rm "${BATS_TEST_TMPDIR}/commands/codex" "${HOME}/.local/bin/plannotator"
  run_update plannotator codex
  [ "${status}" -eq 0 ]
  run ! grep -Eq '^(plannotator|codex) ' "${UPDATE_CALLS}"
}

@test "an up-to-date Plannotator is only checked" {
  run_update plannotator
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'Up to date'* ]]
  [ "$(grep -c '^plannotator update' "${UPDATE_CALLS}")" -eq 1 ]
  [[ "${output}" != *'notices'* ]]
}

@test "a new Plannotator release is installed by the native updater with the git limits" {
  export PLANNOTATOR_LATEST=0.29.5
  run_update plannotator
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'Updated to 0.29.5.'* ]]
  [ "$(grep -c '^plannotator update$' "${UPDATE_CALLS}")" -eq 1 ]
  # the Claude Code plugin fetch must not hang on a slow route; the caller's limits win
  grep -q '^plannotator: git 1 60$' "${UPDATE_CALLS}"
  : >"${UPDATE_CALLS}"
  GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=10 run_update plannotator
  grep -q '^plannotator: git 1000 10$' "${UPDATE_CALLS}"
}

run_terminal_update() {
  # BSD and util-linux script take the command differently.
  if [ "${OSTYPE#darwin}" != "${OSTYPE}" ]; then
    run script -q /dev/null /bin/bash "${SELF_UPDATE_TEST_ROOT}/bin/self-update" plannotator
  else
    # The shell started by script expands the exported fixture path.
    # shellcheck disable=SC2016
    run script -qec '/bin/bash "$SELF_UPDATE_TEST_ROOT/bin/self-update" plannotator' /dev/null
  fi
}

@test "only interactive Plannotator binary downloads get a curl meter, including retries" {
  export PLANNOTATOR_LATEST=0.29.64 PLANNOTATOR_TEST_DOWNLOAD=1
  run_update plannotator
  [ "${status}" -eq 0 ]
  grep -q '^curl -fsSL -C - .*tar.xz$' "${UPDATE_CALLS}"
  run ! grep -q -- '--no-silent' "${UPDATE_CALLS}"

  : >"${UPDATE_CALLS}"
  run_terminal_update
  [ "${status}" -eq 0 ]
  [ "$(grep -c -- '--no-silent' "${UPDATE_CALLS}")" -eq 1 ]
  grep -q '^curl -fsSL -C - -o partial file .*tar.xz --no-silent$' "${UPDATE_CALLS}"
  grep -q '^curl -fsSLI .*tar.xz$' "${UPDATE_CALLS}"
  grep -q '^curl -fsSL .*sha256$' "${UPDATE_CALLS}"
  [[ "${output}" != *'Average Speed'* && "${output}" != *'Dload'* ]]
  [[ "${output}" == *$'\r\033[KConnecting... 0:00:24\r\033[K0%  335k/66.4M  94kB/s  left 1:36:32'* ]]
}

@test "the compact meter drops the ETA before it wraps in a narrow pane" {
  export PLANNOTATOR_LATEST=0.29.64 PLANNOTATOR_TEST_DOWNLOAD=1 METER_COLS=32
  run_terminal_update
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'0%  335k/66.4M  94kB/s'* && "${output}" != *'left'* ]]
}

@test "the compact meter preserves curl failures for the installer" {
  export PLANNOTATOR_LATEST=0.29.64 PLANNOTATOR_TEST_DOWNLOAD=1 CURL_TEST_EXIT=28
  run_terminal_update
  [[ "${output}" == *'Connecting...'* && "${output}" != *'Updated to'* ]]
}

@test "an interrupted Plannotator update stops the whole run, even with --keep-going" {
  export PLANNOTATOR_UPDATE_EXIT=130
  run_update --keep-going plannotator codex
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'self-update: plannotator: interrupted'* ]]
  run ! grep -q '^codex ' "${UPDATE_CALLS}"
}

@test "strict mode stops on a Plannotator update failure" {
  export PLANNOTATOR_UPDATE_EXIT=1
  run_update plannotator codex
  [ "${status}" -eq 1 ]
  run ! grep -q '^codex ' "${UPDATE_CALLS}"
}

@test "keep-going reports Plannotator failure and still checks Codex" {
  export PLANNOTATOR_UPDATE_EXIT=1
  run_update --keep-going all
  [ "${status}" -eq 2 ]
  [[ "${output}" == *'finished with failures:'*'plannotator_update'* ]]
  grep -q '^codex app-server daemon version$' "${UPDATE_CALLS}"
}

@test "failed Codex version query never triggers an update" {
  export CODEX_QUERY_EXIT=7
  run_update --keep-going codex plannotator
  [ "${status}" -eq 2 ]
  [[ "${output}" == *'sync_codex_daemon'* ]]
  run ! grep -q '^codex app-server daemon update' "${UPDATE_CALLS}"
  grep -q '^plannotator update$' "${UPDATE_CALLS}"
}

@test "malformed or incomplete Codex responses fail without updating" {
  local response
  for response in 'not json' '{}' '{"cliVersion":"0.163.0","managedCodexVersion":"","appServerVersion":null}'; do
    export CODEX_VERSION_JSON="${response}"
    run_update --keep-going codex
    [ "${status}" -eq 2 ]
    run ! grep -q '^codex app-server daemon update' "${UPDATE_CALLS}"
  done
}

@test "missing jq fails visibly without restarting Codex" {
  rm "${BATS_TEST_TMPDIR}/commands/jq"
  # macOS may also ship /usr/bin/jq; shadow it to simulate an unavailable parser.
  printf '#!/bin/bash\nexit 127\n' >"${BATS_TEST_TMPDIR}/commands/jq"
  chmod +x "${BATS_TEST_TMPDIR}/commands/jq"
  run_update --keep-going codex
  [ "${status}" -eq 2 ]
  run ! grep -q '^codex app-server daemon update' "${UPDATE_CALLS}"
}

@test "Codex update failure respects strict and keep-going modes" {
  export CODEX_VERSION_JSON='{"cliVersion":"0.163.0","managedCodexVersion":"0.162.1","appServerVersion":"0.162.1"}'
  export CODEX_UPDATE_EXIT=7
  run_update codex plannotator
  [ "${status}" -eq 1 ]
  run ! grep -q '^plannotator ' "${UPDATE_CALLS}"
  run_update --keep-going codex plannotator
  [ "${status}" -eq 2 ]
  grep -q '^plannotator update$' "${UPDATE_CALLS}"
}

@test "Docker images are pulled when the daemon answers" {
  run_update docker
  [ "${status}" -eq 0 ]
  grep -q '^docker pull example/image:latest$' "${UPDATE_CALLS}"
  [[ "${output}" == *'Docker images were updated'* ]]
}

@test "a stopped Docker daemon is skipped and not reported as updated" {
  export DOCKER_INFO_EXIT=1
  run_update docker
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'Docker daemon is not running; images were not updated'* ]]
  [[ "${output}" != *'Docker images were updated'* ]]
  run ! grep -Eq '^docker (images|pull)' "${UPDATE_CALLS}"
}

@test "notices are repeated at the very end of the run" {
  # the common Brewfile, a stopped Docker daemon and a typo: the run succeeds, with notices
  export DOCKER_INFO_EXIT=1
  run_update brew docker nonsense
  [ "${status}" -eq 0 ]
  local summary
  summary=$(printf '%s\n' "${output}" | sed -n '/^self-update: finished with notices:$/,$p')
  # in the order they happened: the arguments are read before any step runs
  [[ "${summary}" == "self-update: finished with notices:"*'  unknown type: nonsense'*"  no Brewfile for host 'test-host'"*'  Docker daemon is not running; images were not updated' ]]
  # after the last line of the run, so it is the last thing on the screen
  [[ "${output}" == *'source '*'finished with notices:'* ]]
  # each notice is also printed when it happens
  [ "$(grep -c 'Docker daemon is not running' <<<"${output}")" -eq 2 ]
  [ -z "$(ls -A "${TMPDIR}")" ]
}

@test "a notice in a failed run is still repeated at the end" {
  export DOCKER_INFO_EXIT=1 PLANNOTATOR_UPDATE_EXIT=1
  run_update --keep-going docker plannotator
  [ "${status}" -eq 2 ]
  [[ "${output}" == *'finished with failures:'*'plannotator_update'*'finished with notices:'*'Docker daemon is not running'* ]]
  [ -z "$(ls -A "${TMPDIR}")" ]
}

@test "a run without notices prints no summary of them" {
  run_update docker
  [ "${status}" -eq 0 ]
  [[ "${output}" != *'notices'* ]]
  [ -z "$(ls -A "${TMPDIR}")" ]
}
