# @summary Manages the periodic renewal of lego certificates
#
# On Linux a systemd timer is used, on Windows a scheduled task.
#
# @param provider
#   Scheduler used for renewal: 'systemd' (Linux) or 'scheduled_task' (Windows).
# @param timer_interval
#   systemd OnCalendar expression (only used with the systemd provider).
# @param task_start_time
#   Daily start time (HH:MM) of the Windows scheduled task (only used with the scheduled_task provider).
#
# @example
#   include lego::renew
class lego::renew (
  Enum['systemd', 'scheduled_task'] $provider = $lego::renew_provider,
  String[1] $timer_interval = $lego::renew_timer_interval,
  Pattern[/\A\d{2}:\d{2}\z/] $task_start_time = '03:00',
  Stdlib::AbsolutePath $config_dir = $lego::config_dir,
  String[1] $config_filename = $lego::config_filename,
  Stdlib::AbsolutePath $install_path = $lego::install_path,
  String[1] $version = $lego::version,
) {
  $config_path = "${config_dir}/${config_filename}"

  case $provider {
    'systemd': {
      systemd::timer { 'lego-renewal.timer':
        timer_content   => epp("${module_name}/systemd.renewal.timer.epp", {
            timer_interval => $timer_interval,
        }),
        service_content => epp("${module_name}/systemd.renewal.service.epp", {
            config_path => $config_path,
        }),
        active          => true,
        enable          => true,
      }
    }
    'scheduled_task': {
      $lego_exe = regsubst("${install_path}/lego-${version}/lego.exe", '[/\\\\]+', '\\', 'G')
      $win_config_path = regsubst($config_path, '[/\\\\]+', '\\', 'G')

      scheduled_task { 'lego-renewal':
        ensure    => present,
        enabled   => true,
        command   => $lego_exe,
        arguments => "--config \"${win_config_path}\"",
        trigger   => [{
            schedule   => 'daily',
            start_time => $task_start_time,
        }],
      }
    }
    default: {
      fail("unsupported renew provider: ${provider}")
    }
  }
}
