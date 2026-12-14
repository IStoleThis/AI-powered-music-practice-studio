"""Summarises the six-stem ONNX model: ops, initializer sizes, subgraphs, inputs/outputs."""
import collections
import sys

import onnx
from onnx import numpy_helper

model = onnx.load(sys.argv[1])
graph = model.graph
opsets = [(o.domain or "ai.onnx", o.version) for o in model.opset_import]
print(f"PROBE ir {model.ir_version} | opsets {opsets} | producer {model.producer_name} {model.producer_version}")
print(f"PROBE nodes {len(graph.node)} | initializers {len(graph.initializer)} | value_info {len(graph.value_info)}")

ops = collections.Counter(node.op_type for node in graph.node)
print("PROBE ops " + ", ".join(f"{op}:{count}" for op, count in ops.most_common()))

by_dtype = collections.Counter()
sizes = []
for tensor in graph.initializer:
    array = numpy_helper.to_array(tensor)
    by_dtype[array.dtype.name] += array.nbytes
    sizes.append((array.nbytes, tensor.name, list(tensor.dims), array.dtype.name))
for node in graph.node:
    if node.op_type == "Constant":
        for attribute in node.attribute:
            if attribute.type == onnx.AttributeProto.TENSOR:
                array = numpy_helper.to_array(attribute.t)
                by_dtype["Constant node " + array.dtype.name] += array.nbytes
                sizes.append((array.nbytes, "Constant:" + node.name, list(attribute.t.dims), array.dtype.name))
print("PROBE tensor bytes by dtype " + ", ".join(f"{k}: {v / 1048576:.1f} MB" for k, v in by_dtype.items()))
for nbytes, name, dims, dtype in sorted(sizes, reverse=True)[:12]:
    print(f"PROBE   largest {nbytes / 1048576:7.1f} MB {dtype:8} {dims} {name[:80]}")

subgraph_ops = [n.op_type for n in graph.node
                if any(a.type in (onnx.AttributeProto.GRAPH, onnx.AttributeProto.GRAPHS) for a in n.attribute)]
print(f"PROBE nodes with subgraphs: {collections.Counter(subgraph_ops) or 'none'}")

initializer_types = {t.name: t.data_type for t in graph.initializer}
fp16_casts = sum(1 for n in graph.node if n.op_type == "Cast" and n.input
                 and initializer_types.get(n.input[0]) == onnx.TensorProto.FLOAT16)
print(f"PROBE Cast nodes reading fp16 initializers: {fp16_casts}")


def describe(value):
    dims = [d.dim_param or d.dim_value for d in value.type.tensor_type.shape.dim]
    return f"{value.name} {onnx.TensorProto.DataType.Name(value.type.tensor_type.elem_type)} {dims}"


print("PROBE inputs " + "; ".join(describe(v) for v in graph.input if v.name not in initializer_types))
print("PROBE outputs " + "; ".join(describe(v) for v in graph.output))
