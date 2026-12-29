# Embedded verbatim in the release manifest. Runs once, on Return in Switchblade.
require "digest"
require "tmpdir"
require "json"
require "securerandom"

APP = "Caffeine Actions.app"
LS = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
SB = "/Applications/Switchblade.app/Contents/MacOS/switchblade"
TEMPLATE = "sbcaf-" + "0" * 32

def run(message, *args)
  raise message unless system(*args, out: File::NULL, err: File::NULL)
end

def install(config, url, checksum)
  setup = config + "/extensions/caffeine-setup"
  manifest = setup + "/switchblade.toml"
  dest = config + "/extensions/caffeine"
  raise "Requires Apple silicon and macOS 15 or later" unless
    `/usr/sbin/sysctl -n hw.optional.arm64`.strip == "1" && `/usr/bin/sw_vers -productVersion`.to_i >= 15
  raise "Move Switchblade to Applications first" unless File.executable?(SB)
  raise "Unexpected extension path" if [setup, manifest, dest].any? { |path| File.symlink?(path) }
  raise "Reinstall Caffeine setup" unless File.read(manifest).include?(checksum)
  if File.exist?(dest)
    old = dest + "/switchblade.toml"
    raise "The caffeine folder is already in use" unless File.file?(dest + "/caffeine") &&
      File.file?(old) && File.read(old).include?('slug = "caffeine"')
  end

  Dir.mktmpdir("caffeine-", config) do |tmp|
    zip = tmp + "/pack.zip"
    pack = tmp + "/pack"
    run("Download failed. Check your connection and retry", "/usr/bin/curl", "-q", "-fsSL",
        "--proto", "=https", "--proto-redir", "=https", "--max-time", "10",
        "--max-filesize", "5000000", "-o", zip, url)
    raise "Download checksum mismatch" unless Digest::SHA256.file(zip).hexdigest == checksum
    run("Could not extract Caffeine", "/usr/bin/ditto", "-x", "-k", zip, pack)
    app = pack + "/" + APP
    scheme = "sbcaf-" + SecureRandom.hex(16)
    [pack + "/switchblade.toml", pack + "/plugin.wasm", app + "/Contents/Info.plist"].each do |path|
      data = File.binread(path)
      raise "Invalid Caffeine package" unless data.gsub!(TEMPLATE, scheme)
      File.binwrite(path, data)
    end
    unless ENV["SWITCHBLADE_HOME"].to_s.empty?
      path = pack + "/switchblade.toml"
      data = File.read(path)
      data.sub!('"~/.config/switchblade/extensions/caffeine/caffeine"') { JSON.generate(dest + "/caffeine") }
      File.write(path, data)
    end
    run("Signing failed", "/usr/bin/codesign", "--force", "--sign", "-", app)
    [app, pack + "/caffeine"].each do |path|
      run("Signature check failed", "/usr/bin/codesign", "--verify", "--strict", path)
    end
    run("Switchblade rejected Caffeine", SB, "ext", "validate", pack)

    if File.exist?(dest)
      backups = config + "/backups"
      Dir.mkdir(backups, 0700) unless File.directory?(backups)
      backup = backups + "/caffeine-" + Time.now.strftime("%Y%m%d-%H%M%S") + "-" + SecureRandom.hex(3)
      File.rename(dest, backup)
    end
    begin
      File.rename(pack, dest)
      run("Could not register Caffeine Actions", LS, "-f", dest + "/" + APP)
    rescue StandardError
      File.rename(dest, pack) unless File.exist?(pack)
      File.rename(backup, dest) if backup
      raise
    end
    system(LS, "-u", backup + "/" + APP, out: File::NULL, err: File::NULL) if backup
    File.unlink(manifest)
    Dir.rmdir(setup) if Dir.empty?(setup)
  end
end

begin
  url, checksum, action, duration = ARGV
  raise "Unknown Caffeine command" unless %w[toggle status stop].include?(action)
  raise "Unexpected duration" if duration && action != "toggle"
  root = ENV["SWITCHBLADE_HOME"]
  config = root.to_s.empty? ? ENV.fetch("HOME") + "/.config/switchblade" : root + "/config"
  File.open(config + "/extensions/caffeine-setup/switchblade.toml", "r") do |lock|
    raise "Setup is already running" unless lock.flock(File::LOCK_EX | File::LOCK_NB)
    install(config, url, checksum)
  end
  # Preserve the user's first action and return the native command's output.
  # Pass the optional duration as a single, literal argument.
  helper = config + "/extensions/caffeine/caffeine"
  exec(helper, action, *[duration].compact)
rescue StandardError => e
  puts "Caffeine could not run: #{e.message}"
  exit 1
end
