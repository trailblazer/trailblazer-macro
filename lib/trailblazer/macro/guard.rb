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
          def evaluate(lib_ctx, flow_options, decision, **)
            return lib_ctx, flow_options, [!!decision, provider]
          end
        end

        class Atom < DSL::Atom
          # Build the policy node via the normalizer.
          def build_node(exec_context:, provider:, **options) # called via Normalizer.evaluate_macro
            guard = Trailblazer::Activity::Step.build(provider, binary: false, exec_context: exec_context)

            policy_context = Context.new(provider)

            node = Circuit.Builder(
              [:invoke_guard, node: guard],
              [:evaluate, :evaluate, Circuit::Task::Adapter::LibInterface::InstanceMethod],
            )

            id_for_node, policy_node = Macro::Policy.build(
              node,
              policy_context: policy_context,
              **options
            )

            {
              id: id_for_node,
              node_for_call_task: policy_node,
            }
          end

        end
      end
    end
  end
end
