module Trailblazer
  module Macro
    NoopHandler = lambda { |lib_ctx, flow_options, *| return lib_ctx, flow_options, Activity::Left }

    module Rescue
      DEFAULT_EXCEPTIONS = [StandardError].freeze

      class Atom < DSL::Atom
        def build_node(
          exceptions:,
          handler:,
          lib_interface:,
          exec_context:,
          macro_index:,
          id: Macro.id_for(handler, macro: :Rescue, macro_index: macro_index),
          **options # TODO: remove?
        )
          node_for_rescue_handler =
            if lib_interface
              # Circuit::Node[handler, Circuit::Task::Adapter::LibInterface]
              Activity::Step.build(handler, binary: false, exec_context: exec_context, adapters: Activity::Step::ADAPTERS_FOR_LIB, copy_from_outer_ctx: [:target_ctx, :exception])
            else
              in_node, out_node = input_and_output_nodes_for_rescue_handler

              node = Circuit.Builder(
                [:in, node: in_node],
                [:handler, node: Activity::Step.build(handler, binary: true, exec_context: exec_context)],
                [:out, node: out_node],
              )
            end

          exceptions = DEFAULT_EXCEPTIONS unless exceptions.any?

          wrap_options = Wrap.build_node(handler_for_wrap: Runtime.new(exceptions), id: id, exec_context: exec_context, macro_index: nil, **options)

          node = wrap_options[:node_for_call_task]
          circuit = node.task

          new_resolver_for_invoke_handler = Circuit::Resolver::Conditional.new([Runtime::Rescued], :handle_rescue, :translate_signal)

          circuit = Circuit::Adds.(circuit,
            [:handle_rescue, node_for_rescue_handler, :before, :translate_signal],
            # Only change the resolver for {invoke_handler}.
            [:invoke_handler, circuit.nodes[:invoke_handler], :replace, :invoke_handler,
              resolver: new_resolver_for_invoke_handler
            ],
          ) # DISCUSS: patch? grabbing the original invoke_handler node is a contract breach.

          return wrap_options.merge(
            node_for_call_task: node.class[circuit, node.adapter, copy_to_outer_ctx: node.copy_to_outer_ctx] # FIXME: better way to "clonstumize" node
          )
        end

        # FIXME: better API in vm.
        def input_and_output_nodes_for_rescue_handler(provider: Runtime.method(:exception_to_value))
          custom_inject = Class.new(Activity::VariableMapping::DSL::Inject) do
            def initialize(provider) = @provider = provider

            def call(*) # This is called in {VM::Input.convert_tuples_to_node}.
              # A filter with circuit interface.
              inject_node = Activity::VariableMapping::Runtime::Filter.build(
                args_for_step_build: [@provider, adapters: Activity::Step::ADAPTERS_FOR_LIB],
                id: :inject_exception,
                write_name: :exception,
                wrap: true
              )

              return [
                ["rescue.inject.exception", node: inject_node],
              ]
            end
          end.new(provider)

          return Activity::VariableMapping.nodes(custom_inject => nil, exec_context: self)
        end
      end

      module Helper
        def Rescue(*exceptions, handler: NoopHandler, lib_interface: false, **options, &block)
          lib_interface = true if handler == NoopHandler

          return Atom.new({exceptions: exceptions, handler: handler, block: block, lib_interface: lib_interface, **options})
        end
      end

      class Runtime < Struct.new(:exceptions)
        Rescued = Class.new

        def call(lib_ctx, flow_options, signal, **circuit_options, &block)
          begin
            return yield(lib_ctx, flow_options, signal, **circuit_options)
          rescue *exceptions => exception
            # puts "exception"
            return lib_ctx.merge(exception: exception), flow_options, Rescued
          end
        end

        # Called in the In pipe before the Rescue handler.
        def self.exception_to_value(lib_ctx, flow_options, _, exception:, **)
          return lib_ctx, flow_options, exception
        end
      end
    end # Rescue
  end
end

# TODO: add docs test with File.read step that fails (easier to understand)
