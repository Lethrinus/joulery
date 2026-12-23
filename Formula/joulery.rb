class Joulery < Formula
  desc "Shows your iPhone's battery in the Mac menu bar, next to AirPods and accessories"
  homepage "https://github.com/Lethrinus/joulery"
  url "https://github.com/Lethrinus/joulery/archive/refs/tags/v0.2.0.tar.gz"
  sha256 "fff8c041a936c3f3368b4a20a4e28592e49c6eae0a0960be489a526806aa821f"
  license "MIT"

  depends_on macos: :sonoma

  def install
    ENV["NATIVE"] = "1"
    system "scripts/build-app.sh", "--disable-sandbox"
    prefix.install "build/Joulery.app"
    (bin/"joulery").write <<~SH
      #!/bin/sh
      [ $# -gt 0 ] && exec "#{opt_prefix}/Joulery.app/Contents/MacOS/Joulery" "$@"
      exec open "#{opt_prefix}/Joulery.app"
    SH
  end

  service do
    run opt_prefix/"Joulery.app/Contents/MacOS/Joulery"
  end

  def caveats
    "Open it with `joulery`."
  end

  test do
    plist = prefix/"Joulery.app/Contents/Info.plist"
    assert_equal version.to_s, shell_output("plutil -extract CFBundleShortVersionString raw #{plist}").strip
    assert_path_exists prefix/"Joulery.app/Contents/Resources/Joulery.icns"
  end
end
