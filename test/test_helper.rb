require "minitest/autorun"

require "trailblazer/macro"
require "trailblazer/developer"
require "trailblazer/core"
require "trailblazer/operation"

# FIXME: who loads the macros where?
# [Trailblazer::Operation].each do |topology|
[Trailblazer::Activity::FastTrack,  # DISCUSS: remove?
  Trailblazer::Operation # we need to add this because we're using :adds, so both normalizers get updated.
].each do |topology|
  _, _, builder, helpers_module = Trailblazer::Activity::DSL::Topology.build(
    builder: topology.config.builder,
    default_options: {},
    **Trailblazer::Macro::TOPOLOGY_BUILD_OPTIONS # :helpers and :adds
  )

  topology.config.builder = builder
  topology.include helpers_module
end

T = Trailblazer::Core

Memo = Struct.new(:id, :body) do
  def self.find(id)
    return new(id, "Yo!") if id
    nil
  end
end

module Rehash
  def rehash(ctx, seq:, rehash_raise: false, **)
    seq << :rehash
    raise rehash_raise if rehash_raise
    true
  end
end

Minitest::Spec.class_eval do
  include Trailblazer::Core::Utils::AssertRun
  include Trailblazer::Core::Utils::AssertEqual

  MY_STRATEGY_TO_PATCH_THE_TOPOLOGY_CIRCUIT =
    Trailblazer::Activity::DSL::Feature::Patch::Strategy.new(Trailblazer::Activity::DSL::Feature::Patch::Strategy::PATCH_TOPOLOGY_CIRCUIT)
end
