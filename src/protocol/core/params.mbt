///|
pub(open) trait Params {
  fn schema() -> JsonSchema
  fn from_json(Json) -> Self raise ToolError
  fn to_json(Self) -> Json
}

///|
#derive(Debug)
pub struct JsonSchema {
  type_name : String
  description : String
  properties : Map[String, JsonSchema]?
  required : Array[String]?
  items : JsonSchema?
  default : Json?
}

///|
pub suberror ToolError {
  ToolError(String)
}

///|
pub(all) enum ParamKind {
  String
  Integer
  Number
  Boolean
  Array(ParamKind)
  Object(Map[String, ParamKind])
}

///|
fn mk_schema(
  type_name : String,
  description : String,
  properties? : Map[String, JsonSchema],
  required? : Array[String],
  items? : JsonSchema,
) -> JsonSchema {
  { type_name, description, properties, required, items, default: None, }
}

///|
pub fn str_schema(desc~ : String = "") -> JsonSchema {
  mk_schema("string", desc)
}

///|
pub fn int_schema(desc~ : String = "") -> JsonSchema {
  mk_schema("integer", desc)
}

///|
pub fn num_schema(desc~ : String = "") -> JsonSchema {
  mk_schema("number", desc)
}

///|
pub fn bool_schema(desc~ : String = "") -> JsonSchema {
  mk_schema("boolean", desc)
}

///|
pub fn arr_schema(item : JsonSchema, desc~ : String = "") -> JsonSchema {
  mk_schema("array", desc, items=item)
}

///|
pub fn obj_schema(
  props : Map[String, JsonSchema],
  req : Array[String],
  desc~ : String = "",
) -> JsonSchema {
  mk_schema("object", desc, properties=props, required=req)
}

///|
pub fn JsonSchema::to_json(s : Self) -> Json {
  let o : Map[String, Json] = { "type": Json::string(s.type_name) }
  let _ = if s.description != "" {
    o["description"] = Json::string(s.description)
  }
  if s.properties is Some(ps) {
    let po : Map[String, Json] = Map([])
    for k, v in ps {
      po[k] = v.to_json()
    }
    o["properties"] = Json::object(po)
  }
  let _ = if s.required is Some(r) {
    o["required"] = Json::array(r.map(Json::string))
  }
  let _ = if s.items is Some(i) { o["items"] = i.to_json() }
  let _ = if s.default is Some(d) { o["default"] = d }
  Json::object(o)
}

///|
pub impl Params for String with fn schema() {
  str_schema(desc="String value")
}

///|
pub impl Params for String with fn from_json(j) {
  guard j is String(s) else { raise ToolError("Expected string") }
  s
}

///|
pub impl Params for String with fn to_json(s) {
  Json::string(s)
}

///|
pub impl Params for Int32 with fn schema() {
  int_schema(desc="Integer value")
}

///|
pub impl Params for Int32 with fn from_json(j) {
  guard j is Number(n, ..) else { raise ToolError("Expected integer") }
  n.to_int()
}

///|
pub impl Params for Int32 with fn to_json(s) {
  Json::number(s.to_double())
}

///|
pub impl Params for Double with fn schema() {
  num_schema(desc="Number value")
}

///|
pub impl Params for Double with fn from_json(j) {
  guard j is Number(n, ..) else { raise ToolError("Expected number") }
  n
}

///|
pub impl Params for Double with fn to_json(s) {
  Json::number(s)
}

///|
pub impl Params for Bool with fn schema() {
  bool_schema(desc="Boolean value")
}

///|
pub impl Params for Bool with fn from_json(j) {
  if j is True {
    true
  } else if j is False {
    false
  } else {
    raise ToolError("Expected boolean")
  }
}

///|
pub impl Params for Bool with fn to_json(s) {
  Json::boolean(s)
}

///|
pub impl[T : Params] Params for Array[T] with fn schema() {
  arr_schema(T::schema(), desc="Array of items")
}

///|
pub impl[T : Params] Params for Array[T] with fn from_json(j) {
  guard j is Array(a) else { raise ToolError("Expected array") }
  a.map(i => T::from_json(i))
}

///|
pub impl[T : Params] Params for Array[T] with fn to_json(s) {
  Json::array(s.map(i => i.to_json()))
}

///|
pub impl[T : Params] Params for T? with fn schema() {
  T::schema()
}

///|
pub impl[T : Params] Params for T? with fn from_json(j) {
  if j is Null {
    None
  } else {
    Some(T::from_json(j))
  }
}

///|
pub impl[T : Params] Params for T? with fn to_json(s) {
  if s is Some(v) {
    v.to_json()
  } else {
    Json::null()
  }
}
