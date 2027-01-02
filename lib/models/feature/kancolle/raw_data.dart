import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'raw_data.freezed.dart';
part 'raw_data.g.dart';

@freezed
class RawData with _$RawData {
  const RawData._();

  const factory RawData({
    required String source,
    required String data,
    required int timestamp,
    Map<String, dynamic>? params,
    int? status,
  }) = _RawData;

  factory RawData.response({
    required String source,
    required String data,
    required Map<String, dynamic> params,
    required int status,
  }) =>
      RawData(
          source: source,
          data: data,
          timestamp: DateTime.now().millisecondsSinceEpoch,
          params: params,
          status: status,
      );

  factory RawData.fromJson(Map<String, dynamic> json) =>
      _$RawDataFromJson(json);

  factory RawData.fromDataLogEntity(DataLogEntity entity) => RawData(
      source: entity.source,
      data: jsonEncode(entity.data),
      timestamp: entity.timestamp);

  /// 記録用の形にする。[json] は [data] を読み取ったもの (大きいデータを2回読み取らないように、読み取り済みのものを渡す)
  DataLogEntity toLogEntity(Map<String, dynamic> json) =>
      DataLogEntity(timestamp: timestamp, source: source, data: json);
}

@freezed
class DataLogEntity with _$DataLogEntity {
  const factory DataLogEntity({
    required int timestamp,
    required String source,
    required Map<String, dynamic> data,
    Map<String, dynamic>? params,
  }) = _DataLogEntity;

  factory DataLogEntity.fromJson(Map<String, dynamic> json) =>
      _$DataLogEntityFromJson(json);
}
