module Trailblazer
  module Macro
    module Wrap
      class Atom < DSL::Atom
        # Build the wrap node via the normalizer.
        def build_node(**options)
          Wrap.build_node(**options)
        end
      end

      def self.build_node(
        handler_for_wrap:,
        adapter: Runtime::YieldAdapter,
        block:,
        macro_index:,
        exec_context:,
        id: Macro.id_for(handler_for_wrap, macro: :Wrap, macro_index: macro_index)
      )

        block_activity, outputs = Macro.block_activity_for(nil, exec_context: exec_context, &block)

        node_for_yield = Runtime::Node::BlockForYield.new(**block_activity.to_node.to_h)

        wrap_circuit = Circuit::Builder.Pipeline(
          [:block_activity, node: node_for_yield], # {:block_for_yield} is now in lib_ctx.
          # [:invoke_handler, Activity::Step.build(handler, binary: true, exec_context: exec_context)
          [:invoke_handler, handler_for_wrap, adapter], # this is where the user's code yields, and we run the {block_activity}.
          [:translate_signal, Runtime.method(:translate_signal), merge_to_lib_ctx: {outputs: outputs}],
        )

        node = Circuit::Node::Scoped[
          wrap_circuit,
          Circuit::Processor,
          copy_to_outer_ctx: [:target_ctx], # TODO: can we make a Activity::Scoped node, that does this automatically?
          options: {
            patch_plan: PATCH_PLAN
          }
        ] # TODO: test we do not leak anything.

        options_for_node = {
          outputs: outputs,
          id: id,
          node_for_call_task: node,
        }

        return options_for_node
      end

      PATCH_PLAN = ->(hop) {
        return [Circuit::Node::Patch::Option[:block_activity, Circuit::Node::Patch::Strategy]],
        [:block_activity],
        Array(hop) # FIXME: always make it array, fix that in DSL:::Patch.
      }

      module Runtime
        # Step in taskWrap after the {Wrap} node.
        def self.translate_signal(lib_ctx, flow_options, signal, outputs:, **)
          translated_signals = {
            Activity::Right               => :success,
            Activity::Left                => :failure,
            Activity::FastTrack::Signal::PassFast => :pass_fast,
            Activity::FastTrack::Signal::FailFast => :fail_fast,
          }

          if semantic = translated_signals[signal]
            signal = outputs.fetch(semantic).signal # the new signal is not Left, but the respective terminus from the {block_activity}.
          end

          return lib_ctx, flow_options, signal
        end

        class YieldAdapter
          def self.call(task, lib_ctx, flow_options, signal, **circuit_options)
            block = lib_ctx.fetch(:block_for_yield)

            task.(lib_ctx, flow_options, signal, **circuit_options, &block)
          end
          # DISCUSS: in order to allow :instance_method as a wrap handler, we'd need to introduce another
          #          Adapter that repeats almost everything of the current LibInterface::InstanceMethod implementation.
        end

        class Node
          class BlockForYield < Circuit::Node
            def call(lib_ctx, flow_options, signal, **circuit_options) # DISCUSS: can we not do that at compile-time, somehow?
              block_for_yield = ->(*args, **kws) { super(*args, **kws) } # this is where the magic's happening. {super} will invoke the {block_activity}.

              return lib_ctx.merge(block_for_yield: block_for_yield), flow_options, signal
            end
          end
        end
      end

      module Helper
        def Wrap(handler_for_wrap, **options, &block)
          return Macro::Wrap::Atom.new({handler_for_wrap: handler_for_wrap, block: block, **options})
        end
      end
    end # Wrap
  end
end
