module Trailblazer
  module Macro
    module Each
      module Signal
        Empty = Class.new
      end

      class Atom < DSL::Atom
        def build_node(**options)
          Each.build_node(**options)
        end
      end

      module Runtime
        module_function

        def init(lib_ctx, flow_options, signal, target_ctx:, **)
          dataset = target_ctx.fetch(:dataset)

          return lib_ctx.merge(
            enumerator: dataset.each_with_index,
          ), flow_options, signal
        end

        def empty?(lib_ctx, flow_options, signal, enumerator:, **)
          return lib_ctx, flow_options, enumerator.size.zero?
        end

        def fetch_value_from_dataset(lib_ctx, flow_options, signal, enumerator:, **)
          value, index = enumerator.next

          return lib_ctx.merge(value: value, index: index), flow_options, "next"

        rescue StopIteration
          # DISCUSS: is there any other way to detect when an enumerator reached the end?
          return lib_ctx, flow_options, signal
        end
      end

      def self.options_for_dataset_from(dataset_from:)
        return {} unless dataset_from

        {
          Activity::Railway.Inject(:dataset, override: true) => dataset_from, # {ctx[:dataset]} is private to {each_activity}.
        }
      end
# FIXME: make easier to read, structural behavior and "features" such as {:collect}.
      module Helper
        # @api private The internals here are considered private and might change at some point.
        def Each(block_activity = nil, **options, &block)
          Atom.new(options.merge(block_activity: block_activity, block: block))
        end
      end

      def self.build_node(
        block_activity: nil,
        dataset_from: nil,
        exec_context:, # from DSL.
        macro_index:, # from DSL.
        block:,
        item_key: :item,
        collect: false,
        id: Macro.id_for(block_activity, macro: :Each, hint: dataset_from, macro_index: macro_index),
        **variable_mapping_options_for_iterated
      )

        block_activity, outputs_from_block_activity = Trailblazer::Macro.block_activity_for(block_activity, exec_context: exec_context, &block)
        failing_termini_signals = outputs_from_block_activity.collect { |_, output| output.signal.is_a?(Activity::Terminus::Failure) ? output.signal : nil }.compact

        iterated_node = Circuit::Builder.Node(block_activity, Circuit::Processor)

        item_and_index_filter = Item_and_index_filterBuilder.new(item_key: item_key)

        # the top level Each node.
        options_for_each = {
          # With this tuple, we're creating another output to handle a potentially empty dataset.
          Activity::Railway.Output(:empty, signal: Signal::Empty) => Activity::Railway.Track(:success)
        }

    collect_value_node_builder = {}
    if collect
      # "per iteration":
      collect_filter = ->(ctx, collected_from_each:, **) { {collected_from_each: collected_from_each += [ctx[:value]] } }
      collect_value_node_builder = {Activity::VariableMapping::DSL.Out() => collect_filter}

      options_for_each.merge!(Activity::Railway.Inject(:collected_from_each) => ->(*) { [] })
      options_for_each.merge!(Activity::Railway.Out() => [:collected_from_each])
    end

        in_node, out_node = Each.input_and_output_nodes_for_iterated(item_and_index_filter, collect_value_node_builder, variable_mapping_options_for_iterated)

        each_node = Circuit.Builder(
          [:init, Runtime.method(:init)],
          [:empty?, Runtime.method(:empty?),  connections: {true => [nil, Signal::Empty], false => [:fetch_value_from_dataset, false]}],
          [:fetch_value_from_dataset, Runtime.method(:fetch_value_from_dataset),
            connections: Circuit::Resolver::Conditional.new(["next"], :input_for_iteration, nil)
          ],
          [:input_for_iteration, node: in_node],
          [:user_logic, node: iterated_node],
          [:output_for_iteration, node: out_node, connections: Circuit::Resolver::Conditional.new(failing_termini_signals, nil, :fetch_value_from_dataset)], # DISCUSS: vmin/user_logic/vm_out could be separate, nested activity.

          copy_from_outer_ctx: [:target_ctx], copy_to_outer_ctx: [:target_ctx], scoped: true
        )

        # TODO: explicit test that :value and :enumerator etc don't leak to the outside.

        options_for_dataset_from = Each.options_for_dataset_from(dataset_from: dataset_from)

        options = {
          node_for_call_task: each_node,
          outputs: outputs_from_block_activity,
          id: id,
          **options_for_dataset_from,
          **options_for_each,
        }

        return options
      end

       # DSL options added to {block_activity} to implement {collect: true}.
      def self.options_for_collect(collect:)
        return {} unless collect

        {
          Activity::Railway.Inject(:collected_from_each) => ->(ctx, **) { [] }, # this is called only once.
          Activity::Railway.Out() => ->(ctx, collected_from_each:, **) { {collected_from_each: collected_from_each += [ctx[:value]] } }
        }
      end

      # Mimick the i/o DSL for the iterated activity, and return the in and out nodes.
      def self.input_and_output_nodes_for_iterated(item_and_index_filter, collect_value_node_builder, variable_mapping_options_for_iterated)
        # TODO: we're mimicking the dsl gem here in order to get i/o. very error-prone and leaky. and (too?) much knowledge about öy.
        lib_ctx, _ = Activity::VariableMapping::DSL::Normalizer.disect_input_and_output({}, {}, nil,
          item_and_index_filter => nil, # acts like Inject().
          Activity::VariableMapping::DSL.Out() => [],
          **collect_value_node_builder,
          **variable_mapping_options_for_iterated
        )

        lib_ctx, _ = Activity::VariableMapping::DSL::Normalizer.convert_dsl_to_nodes({}, {}, nil,
          exec_context: self,
          **lib_ctx
        )

        return lib_ctx[:node_for_input], lib_ctx[:node_for_output]
      end

      Item_and_index_filterBuilder = Class.new(Activity::VariableMapping::DSL::Inject) do
        def initialize(item_key:)
          @item_key = item_key
        end

        def call(*) # This is called in {VM::Input.convert_tuples_to_node}.
          # A filter with circuit interface.
          index_provider_filter = ->(lib_ctx, flow_options, _, index:, **) { return lib_ctx, flow_options, index }
          value_provider_filter = ->(lib_ctx, flow_options, _, value:, **) { return lib_ctx, flow_options, value }

          index_node = Activity::VariableMapping::Runtime::Filter::Wrapped.build_node(
            provider_node: Circuit::Node[index_provider_filter, Circuit::Task::Adapter::LibInterface],
            id: :add_index,
            write_name: :index
          )

          item_node = Activity::VariableMapping::Runtime::Filter::Wrapped.build_node(
            provider_node: Circuit::Node[value_provider_filter, Circuit::Task::Adapter::LibInterface],
            id: :add_item,
            write_name: @item_key
          )

          return [
            ["each.in.index", node: index_node],
            ["each.in.item", node: item_node]
          ]
        end
      end
    end
  end

  # if const_defined?(:Developer) # FIXME: how do you properly check for a gem?
  #   Developer::Trace::Debugger.add_normalizer_step!(
  #     Macro::Each.method(:compute_runtime_id),
  #     id:     "Each.runtime_id",
  #     append: :runtime_id, # so that the following {#runtime_path} picks up those changes made here.
  #   )
  # end
end
