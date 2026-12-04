part of 'default.dart';

class UpsertCurrentUserVariablesBuilder {
  Optional<String> _email = Optional.optional(nativeFromJson, nativeToJson);
  Optional<String> _displayName = Optional.optional(nativeFromJson, nativeToJson);

  final FirebaseDataConnect _dataConnect;
  UpsertCurrentUserVariablesBuilder email(String? t) {
   _email.value = t;
   return this;
  }
  UpsertCurrentUserVariablesBuilder displayName(String? t) {
   _displayName.value = t;
   return this;
  }

  UpsertCurrentUserVariablesBuilder(this._dataConnect, );
  Deserializer<UpsertCurrentUserData> dataDeserializer = (dynamic json)  => UpsertCurrentUserData.fromJson(jsonDecode(json));
  Serializer<UpsertCurrentUserVariables> varsSerializer = (UpsertCurrentUserVariables vars) => jsonEncode(vars.toJson());
  Future<OperationResult<UpsertCurrentUserData, UpsertCurrentUserVariables>> execute() {
    return ref().execute();
  }

  MutationRef<UpsertCurrentUserData, UpsertCurrentUserVariables> ref() {
    UpsertCurrentUserVariables vars= UpsertCurrentUserVariables(email: _email,displayName: _displayName,);
    return _dataConnect.mutation("UpsertCurrentUser", dataDeserializer, varsSerializer, vars);
  }
}

@immutable
class UpsertCurrentUserUserUpsert {
  final String uid;
  UpsertCurrentUserUserUpsert.fromJson(dynamic json):
  
  uid = nativeFromJson<String>(json['uid']);
  @override
  bool operator ==(Object other) {
    if(identical(this, other)) {
      return true;
    }
    if(other.runtimeType != runtimeType) {
      return false;
    }

    final UpsertCurrentUserUserUpsert otherTyped = other as UpsertCurrentUserUserUpsert;
    return uid == otherTyped.uid;
    
  }
  @override
  int get hashCode => uid.hashCode;
  

  Map<String, dynamic> toJson() {
    Map<String, dynamic> json = {};
    json['uid'] = nativeToJson<String>(uid);
    return json;
  }

  UpsertCurrentUserUserUpsert({
    required this.uid,
  });
}

@immutable
class UpsertCurrentUserData {
  final UpsertCurrentUserUserUpsert user_upsert;
  UpsertCurrentUserData.fromJson(dynamic json):
  
  user_upsert = UpsertCurrentUserUserUpsert.fromJson(json['user_upsert']);
  @override
  bool operator ==(Object other) {
    if(identical(this, other)) {
      return true;
    }
    if(other.runtimeType != runtimeType) {
      return false;
    }

    final UpsertCurrentUserData otherTyped = other as UpsertCurrentUserData;
    return user_upsert == otherTyped.user_upsert;
    
  }
  @override
  int get hashCode => user_upsert.hashCode;
  

  Map<String, dynamic> toJson() {
    Map<String, dynamic> json = {};
    json['user_upsert'] = user_upsert.toJson();
    return json;
  }

  UpsertCurrentUserData({
    required this.user_upsert,
  });
}

@immutable
class UpsertCurrentUserVariables {
  late final Optional<String>email;
  late final Optional<String>displayName;
  @Deprecated('fromJson is deprecated for Variable classes as they are no longer required for deserialization.')
  UpsertCurrentUserVariables.fromJson(Map<String, dynamic> json) {
  
  
    email = Optional.optional(nativeFromJson, nativeToJson);
    email.value = json['email'] == null ? null : nativeFromJson<String>(json['email']);
  
  
    displayName = Optional.optional(nativeFromJson, nativeToJson);
    displayName.value = json['displayName'] == null ? null : nativeFromJson<String>(json['displayName']);
  
  }
  @override
  bool operator ==(Object other) {
    if(identical(this, other)) {
      return true;
    }
    if(other.runtimeType != runtimeType) {
      return false;
    }

    final UpsertCurrentUserVariables otherTyped = other as UpsertCurrentUserVariables;
    return email == otherTyped.email && 
    displayName == otherTyped.displayName;
    
  }
  @override
  int get hashCode => Object.hashAll([email.hashCode, displayName.hashCode]);
  

  Map<String, dynamic> toJson() {
    Map<String, dynamic> json = {};
    if(email.state == OptionalState.set) {
      json['email'] = email.toJson();
    }
    if(displayName.state == OptionalState.set) {
      json['displayName'] = displayName.toJson();
    }
    return json;
  }

  UpsertCurrentUserVariables({
    required this.email,
    required this.displayName,
  });
}

