require "test_helper"

class NestedRescueTest < Minitest::Spec
  #---
  # nested raise (i hope people won't use this but it works)
  A = Class.new(RuntimeError)
  Y = Class.new(RuntimeError)

  class NestedInsanity < Trailblazer::Operation
    include T.def_steps(:a, :y, :outer_err, :z, :e, :b, :c, :inner_err)

    step Rescue() {
      step :a
      step Rescue() {
        step :y
        pass ->(ctx, **) { raise Y if ctx["raise-y"] }
        step :z
      }
      step :b
      pass ->(ctx, **) { raise A if ctx["raise-a"] }
      step :c
      left :inner_err
    }
    step :e, id: "nested/e"
    left :outer_err, id: "nested/failure"
  end

  it { assert_run NestedInsanity, seq: [:a, :y, :z, :b, :c, :e], terminus: :success }
  it { assert_run NestedInsanity, target_ctx: {"raise-y" => true, seq: []}, seq: [:a, :y, :inner_err, :outer_err], terminus: :failure }
  it { assert_run NestedInsanity, target_ctx: {"raise-a" => true, seq: []}, seq: [:a, :y, :z, :b, :outer_err], terminus: :failure }

  #-
  # inheritance
  class UbernestedInsanity < NestedInsanity
  end

  it { assert_run UbernestedInsanity, seq: [:a, :y, :z, :b, :c, :e], terminus: :success }
  it { assert_run UbernestedInsanity, target_ctx: {"raise-y" => true, seq: []}, seq: [:a, :y, :inner_err, :outer_err], terminus: :failure }
end



class RescueTest < Minitest::Spec

=begin
plain Rescue()
=end
  class RescueWithoutHandlerTest < Minitest::Spec
    Song = Class.new
    module Song::Activity; end

    #:no-args
    class Song::Activity::Create < Trailblazer::Operation
      step :create_model
      step Rescue() {
        step :upload
        step :rehash
      }
      step :notify
      left :log_error
      #~methods
      include T.def_steps(:create_model, :upload, :notify, :log_error)
      include Rehash
      #~methods end
    end
    #:no-args end

    it { assert_run Song::Activity::Create, seq: [:create_model, :upload, :rehash, :notify], terminus: :success }
    it { assert_run Song::Activity::Create, target_ctx: {rehash_raise: RuntimeError, seq: []}, terminus: :failure, seq: [:create_model, :upload, :rehash, :log_error] }
    it { assert_run Song::Activity::Create, target_ctx: {rehash_raise: :bla, seq: []}, terminus: :failure, seq: [:create_model, :upload, :rehash, :log_error] }
    it { assert_run Song::Activity::Create, target_ctx: {rehash_raise: NoMethodError, seq: []}, terminus: :failure, seq: [:create_model, :upload, :rehash, :log_error] }
  end

=begin
Rescue( SPECIFIC_EXCEPTION, handler: X )
=end
  class RescueWithClassHandlerTest < Minitest::Spec
    Song = Class.new
    module Song::Activity; end

    #:rescue-handler
    class MyHandler
      def self.call(ctx, exception:, **)
        ctx[:exception_class] = exception.class

        false
      end
    end
    #:rescue-handler end

    #:rescue
    class Song::Activity::Create < Trailblazer::Operation
      step :create_model
      step Rescue(RuntimeError, handler: MyHandler) {
        step :upload
        step :rehash
      }
      step :notify
      left :log_error
      #~methods
      include T.def_steps(:create_model, :upload, :notify, :log_error)
      include Rehash
      # def log_error(ctx, **)
      #   raise ctx.inspect
      # end
      #~methods end
    end
    #:rescue end

    it { assert_run Song::Activity::Create, seq: [:create_model, :upload, :rehash, :notify], terminus: :success }
    it do
      lib_ctx, _ = assert_run Song::Activity::Create, target_ctx: {rehash_raise: RuntimeError, seq: []}, terminus: :failure, seq: [:create_model, :upload, :rehash, :log_error]

      assert_equal lib_ctx, {
        target_ctx: {
          rehash_raise: RuntimeError,
          exception_class: RuntimeError,
          seq: [:create_model, :upload, :rehash, :log_error]
        }
      }
    end
    it do
      # Since we don't catch KeyError, execution stops.
      assert_raises KeyError do
        Song::Activity::Create.({seq: [], rehash_raise: KeyError})
      end
    end
  end

  # TODO: we don't leak :exception
  it "we don't leak {:exception}" do
    my_activity = Class.new(Trailblazer::Operation) do
      step Rescue() {
        step :a
        step :b
      }
      # step :capture
      include T.def_steps(:a, :b)
    end

    lib_ctx, _ = assert_run my_activity, seq: [:a, :b], terminus: :success
    assert_equal lib_ctx[:target_ctx].keys, [:seq]

    lib_ctx, _ = assert_run my_activity, seq: Object, terminus: :failure, target_ctx: {seq: Object}
    assert_equal lib_ctx[:target_ctx].keys, [:seq]
  end

  it "we can use {:lib_interface} for the {:instance_method} rescue handler" do
    my_activity = Class.new(Trailblazer::Operation) do
      step Rescue(NoMethodError, handler: :my_handler, lib_interface: true) {
        step :a # this always crashes.
      }

      def my_handler(lib_ctx, flow_options, signal, target_ctx:, exception:, **)
        # TODO: we don't allow, yet, to let out other variables through lib_ctx (see Rescue and Step).
        lib_ctx = lib_ctx.merge(target_ctx: target_ctx.merge(exception_seen_in_my_handler: exception))

        return lib_ctx, flow_options, Trailblazer::Activity::Left
      end
    end

    Trailblazer::Developer.puts(my_activity)

    lib_ctx, _ = assert_run my_activity, seq: [], terminus: :failure,
      expected_ctx_variables: {exception_seen_in_my_handler: NoMethodError}
  end

  it "we can use {:lib_interface} for the {callable} rescue handler" do
    my_activity = Class.new(Trailblazer::Operation) do
      def self.my_handler(lib_ctx, flow_options, signal, target_ctx:, exception:, **)
        # TODO: we don't allow, yet, to let out other variables through lib_ctx (see Rescue and Step).
        lib_ctx = lib_ctx.merge(target_ctx: target_ctx.merge(exception_seen_in_my_handler: exception))

        return lib_ctx, flow_options, Trailblazer::Activity::Left
      end

      step Rescue(NoMethodError, handler: method(:my_handler), lib_interface: true) {
        step :a # this always crashes.
      }
    end

    lib_ctx, _ = assert_run my_activity, seq: [], terminus: :failure,
      expected_ctx_variables: {exception_seen_in_my_handler: NoMethodError}
  end

  class RescueWithModuleHandlerTest < Minitest::Spec
    Memo = Class.new

    module MyHandler
      def self.call(ctx, exception:, **)
        ctx[:exception_class] = exception.class

        false
      end
    end

    class Memo::Create < Trailblazer::Operation
      step :find_model
      step Rescue( RuntimeError, handler: MyHandler ) {
        step :update
        step :rehash
      }
      step :notify
      left :log_error
      include T.def_steps(:find_model, :update, :notify, :log_error)
      include Rehash
    end

    it { assert_run Memo::Create, seq: [:find_model, :update, :rehash, :notify], terminus: :success }
    it do
      lib_ctx, _ = assert_run Memo::Create, target_ctx: {rehash_raise: RuntimeError, seq: []}, terminus: :failure, seq: [:find_model, :update, :rehash, :log_error]

      assert_equal lib_ctx[:target_ctx][:exception_class], RuntimeError
    end
  end

=begin
Rescue( handler: :instance_method )
=end
  class RescueWithMethodHandlerTest < Minitest::Spec
    Memo = Class.new

    #:rescue-method
    class Memo::Create < Trailblazer::Operation
      step :find_model
      step Rescue(RuntimeError, handler: :my_handler) {
        step :update
        step :rehash
      }
      step :notify
      left :log_error
      #~methods
      include T.def_steps(:find_model, :update, :notify, :log_error)
      include Rehash
      #~methods end

      def my_handler(ctx, exception:, **)
        ctx[:exception_class] = exception.class

        false
      end
    end
    #:rescue-method end

    it { assert_run Memo::Create, seq: [:find_model, :update, :rehash, :notify], terminus: :success }
    it do
      lib_ctx, _ = assert_run Memo::Create, target_ctx: {rehash_raise: RuntimeError, seq: []}, terminus: :failure, seq: [:find_model, :update, :rehash, :log_error]

      assert_equal lib_ctx[:target_ctx][:exception_class], RuntimeError
    end
  end

=begin
Rescue(), fast_track: true {}
=end
  class RescueWithFastTrack < Minitest::Spec
    Memo = Class.new

    #:rescue-fasttrack
    class Memo::Create < Trailblazer::Operation
      rescue_block = ->(*) {
        step :update, Output(:failure) => Terminus(:fail_fast)
        step :rehash
      }

      step :find_model
      step Rescue(&rescue_block), fast_track: true
      step :notify
      left :log_error
      #~methods
      include T.def_steps(:find_model, :update, :notify, :log_error, :rehash)
    end

    # Trailblazer::Developer.puts(Memo::Create.config.circuit)
    # pp Memo::Create.config.circuit.flow_map

    it { assert_run Memo::Create, seq: [:find_model, :update, :rehash, :notify], terminus: :success }
    it { assert_run Memo::Create, target_ctx: {update: false, seq: []}, seq: [:find_model, :update], terminus: :fail_fast }
  end

  class RescueIDTest < Minitest::Spec
    class Validate
      def self.call(*)

      end
    end

    it "assigns ID via {Macro.id_for}" do
      my_activity = Class.new(Trailblazer::Operation) do
        step Rescue() {}
        step Rescue(handler: Validate) {}
        step Rescue(handler: :instance_method) {}
        step Rescue() {}, id: "Rescue-1"
        step Rescue(id: "Rescue-2") {}
        # test identical configuration.
        step Rescue() {}
        step Rescue(handler: Validate) {}, id: :rescue_2
      end

      pp my_activity.config.circuit.nodes.keys

      assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:"Rescue/4"]),
        my_activity.config.circuit.nodes.fetch(:"Rescue/4")

      assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:"Rescue/RescueTest::RescueIDTest::Validate"]),
        my_activity.config.circuit.nodes.fetch(:"Rescue/RescueTest::RescueIDTest::Validate")

      assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:"Rescue/instance_method"]),
        my_activity.config.circuit.nodes.fetch(:"Rescue/instance_method")

      assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, ["Rescue-1"]),
        my_activity.config.circuit.nodes.fetch("Rescue-1")

      assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, ["Rescue-2"]),
        my_activity.config.circuit.nodes.fetch("Rescue-2")

      assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:"Rescue/9"]),
        my_activity.config.circuit.nodes.fetch(:"Rescue/9")

      assert_equal Trailblazer::Circuit::Node::Introspect.find_path(my_activity.to_node, [:rescue_2]),
        my_activity.config.circuit.nodes.fetch(:rescue_2)
    end
  end

  class ConformanceTest < Minitest::Spec
    let(:my_activity) do
      Class.new(Trailblazer::Operation) do
        step Rescue(id: :"Rescue/1") {
          step :validate
        }

        def validate(ctx, validate: false, seq:, **)
          seq << :validate
          raise unless validate
          validate
        end
      end
    end

    it "trace" do
      ctx = {validate: false}

      output, _ = capture_io do
        my_activity.wtf?(ctx)
      end

      assert_equal Trailblazer::Core::Utils.strip(output),
%(\e[30m#<Class:0x>\e[0m
|-- \e[30mRescue/1\e[0m
|   `-- \e[37mvalidate\e[0m
`-- \e[30mEnd.failure\e[0m
)
    end

    it "patch" do
      my_activity = self.my_activity

      my_step = T.def_steps(:a).method(:a)

      my_patched_activity = Trailblazer::Activity::DSL::Feature::Patch.(
        my_activity,
        [:"Rescue/1"]
      ) { step my_step, before: :validate }

      # puts Trailblazer::Developer.puts(my_patched_activity.task, task_wrap: true)

      assert_run my_activity, seq: [:validate], terminus: :success, target_ctx: {seq: [], validate: true}
      assert_run my_activity, seq: [:validate], terminus: :failure, target_ctx: {seq: [], validate: false}

      assert_run my_patched_activity, seq: [:a, :validate], terminus: :success, target_ctx: {seq: [], validate: true}
      assert_run my_patched_activity, seq: [:a, :validate], terminus: :failure, target_ctx: {seq: [], validate: false}
    end
  end
end

