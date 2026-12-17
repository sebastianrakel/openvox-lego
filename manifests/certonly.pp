# @summary Obtains a certificate with lego and manages its renewal
#
# The certificate is requested once (guarded by the certificate file).
# Renewal runs `lego ... renew` via a systemd timer on Linux and a
# scheduled task on Windows.
#
# @param domains
#   Domains for the certificate. The first entry determines the certificate filename.
# @param challenge
#   ACME challenge type.
# @param email_address
#   Account email address used for the ACME registration.
# @param dns_provider
#   lego DNS provider name, required when challenge is 'dns'.
# @param environment
#   Environment variables (KEY=value) passed to lego, e.g. DNS provider credentials.# @param manage_renewal
#   Whether to manage a renewal timer / scheduled task for this certificate.
# @param renew_timer_interval
#   systemd OnCalendar expression (Linux only).
# @param renew_task_start_time
#   Daily start time (HH:MM) of the scheduled task (Windows only).
#
# @example
#   lego::certonly { 'example.com': }
define lego::certonly (
  Array[String[1], 1] $domains = [$title],
  Enum['http', 'dns'] $challenge = 'http',
  String[1] $email_address = $lego::email_address,
  Optional[String[1]] $dns_provider = undef,
  Array[String[1]] $environment = [],
  Boolean $manage_renewal = true,
  String[1] $renew_timer_interval = $lego::renew_timer_interval,
  Pattern[/\A\d{2}:\d{2}\z/] $renew_task_start_time = '03:00',
) {
  $is_windows = $facts['os']['family'] == 'windows'
  $title_cleaned = regsubst($title, '^\*\.', '')

  case $challenge {
    'http': {
      $challenge_args = ['--http']
    }
    'dns': {
      if $dns_provider =~ Undef {
        fail("lego::certonly[${title}]: dns_provider is required when challenge is 'dns'")
      }
      $challenge_args = ['--dns', $dns_provider]
    }
    default: {
      fail("unsupported challenge: ${challenge}")
    }
  }

  $binary = $is_windows ? {
    true    => "${lego::install_path}/lego-${lego::version}/lego.exe",
    default => "${lego::install_path}/lego-${lego::version}/lego",
  }

  $args = join(flatten([
        '--accept-tos',
        '--email',
        "'${email_address}'",
        "--path '${lego::config_dir}'",
        $challenge_args,
        $domains.map |$domain| { "-d '${domain}'" },
  ]), ' ')

  $cert_name = regsubst($domains[0], '\*', '_', 'G')
  $cert_file = "${lego::config_dir}/certificates/${cert_name}.crt"

  $run_command = $is_windows ? {
    true    => "& '${binary}' ${args} run",
    default => "'${binary}' ${args} run",
  }

  exec { "lego certonly ${title}":
    command     => $run_command,
    creates     => $cert_file,
    path        => $facts['path'],
    environment => $environment,
    provider    => $is_windows ? { true => 'powershell', default => 'shell' },
  }

  if $manage_renewal {
    if $is_windows {
      $ps_env = join($environment.map |$entry| {
          $key = regsubst($entry, '=.*\z', '', 'M')
          $value = regsubst(regsubst($entry, '\A[^=]*=', '', 'M'), "'", "''", 'G')
          "\$env:${key}='${value}'; "
      }, '')
      $win_binary = regsubst($binary, '/', '\\', 'G')
      $ps_command = regsubst("${ps_env}& '${win_binary}' ${args} renew", '"', '\\"', 'G')

      scheduled_task { "lego-renewal-${title_cleaned}":
        ensure    => present,
        enabled   => true,
        command   => "${facts['system32']}\\WindowsPowerShell\\v1.0\\powershell.exe",
        arguments => "-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command \"${ps_command}\"",
        trigger   => [{
            schedule   => 'daily',
            start_time => $renew_task_start_time,
        }],
        require   => Exec["lego certonly ${title}"],
      }
    } else {
      $env_lines = join($environment.map |$entry| {
          $escaped = regsubst(regsubst($entry, '%', '%%', 'G'), '"', '\\"', 'G')
          "Environment=\"${escaped}\"\n"
      }, '')

      $_service = @("EOT")
        [Service]
        Type=oneshot
        ${env_lines}ExecStart=${binary} ${args} renew
        | EOT

      systemd::timer { "lego-renewal-${title_cleaned}.timer":
        timer_content   => epp("${module_name}/systemd.renewal.timer.epp", {
            timer_interval => $renew_timer_interval,
        }),
        service_content => $_service,
        active          => true,
        enable          => true,
        require         => Exec["lego certonly ${title}"],
      }
    }
  }
}
