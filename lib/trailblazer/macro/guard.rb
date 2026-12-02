module Trailblazer
  module Macro
    module Policy
      module Constants
        module Policy
          def self.Guard(proc, **options, &block)
            Guard::Atom.new({provider: proc, **options})
          end
        end
      end

      module Guard
        class Context < Struct.new(:provider)
          def interpret(lib_ctx, flow_options, decision, **)
            return lib_ctx, flow_options, [!!decision, provider]
          end
        end

        class Atom < DSL::Atom
          # Build the policy node via the normalizer.
          def build_node(exec_context:, provider:, **options) # called via Normalizer.evaluate_macro
            node_for_guard = Trailblazer::Activity::Step.build(provider, binary: false, exec_context: exec_context)

            node = Circuit.Builder(
              [:invoke_guard, node: node_for_guard],
              [:interpret, :interpret, Circuit::Task::Adapter::LibInterface::InstanceMethod],
            )

            Macro::Policy.build(
              node,
              policy_context: context = Context.new(provider),
              exec_context:   context,
              **options
            )
          end

        end
      end
    end
  end
end
