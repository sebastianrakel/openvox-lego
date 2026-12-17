# @summary Manages the installation of lego
#
# Manages the installation of lego
#
# @example
#   include lego::install
class lego::install (
  Enum['package', 'download'] $install_method = $lego::install_method,
  Stdlib::AbsolutePath $install_path = $lego::install_path,
  String[1] $package_name = $lego::package_name,
  String[1] $version = $lego::version,
  Optional[String[1]] $download_source = $lego::download_source,
) {
  $_download_source = $download_source ? {
    undef   => $facts['os']['family'] ? {
      'windows' => "https://github.com/go-acme/lego/releases/download/v${version}/lego_v${version}_windows_amd64.zip",
      default   => "https://github.com/go-acme/lego/releases/download/v${version}/lego_v${version}_linux_amd64.tar.gz",
    },
    default => $download_source,
  }

  case $install_method {
    'package': {
      package { $package_name:
        ensure => $version,
      }
    }
    'download': {
      $extract_path = "${install_path}/lego-${version}"

      file { [
        $install_path,
        $extract_path
      ]:
        ensure => directory,
      }

      if ($facts['os']['family'] == 'windows') {
        archive { 'C:/Windows/Temp/lego.zip':
          source       => $_download_source,
          extract      => true,
          creates      => "${extract_path}/lego.exe",
          extract_path => $extract_path,
        }
      } else {
        archive { '/tmp/lego.tar.gz':
          source       => $_download_source,
          extract      => true,
          creates      => "${extract_path}/lego",
          extract_path => $extract_path,
        }

        file { '/usr/bin/lego':
          ensure => 'link',
          target => "${extract_path}/lego",
          mode   => '+x',
        }
      }
    }
    default: {
      fail("unsupported install method: ${install_method}")
    }
  }

}
