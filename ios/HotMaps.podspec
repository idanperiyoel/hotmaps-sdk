Pod::Spec.new do |s|
  s.name             = 'HotMaps'
  s.version          = '0.1.0'
  s.summary          = 'HotMaps iOS SDK — session replay, heatmaps and frustration/fault analytics for native apps.'
  s.description      = <<-DESC
    Records screens, taps, the screen itself (replay + LIVE), crashes, rage/dead
    taps, identity and funnel events, and streams them to HotMaps. Wire-compatible
    with the HotMaps web + Android SDKs. Consent-first, masked by default options.
  DESC
  s.homepage         = 'https://hotmaps.doogree.co.il'
  s.license          = { :type => 'Proprietary', :text => 'Copyright Doogree. All rights reserved.' }
  s.author           = { 'Doogree' => 'support@doogree.co.il' }
  s.source           = { :git => 'https://github.com/idanperiyoel/hotmaps-sdk.git', :tag => "ios-#{s.version}" }
  s.ios.deployment_target = '13.0'
  s.swift_version    = '5.7'
  s.source_files     = 'ios/Sources/HotMaps/**/*.swift'
  s.frameworks       = 'UIKit', 'Network'
end
