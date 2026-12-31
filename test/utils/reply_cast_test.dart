// ignore_for_file: constant_identifier_names

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Member, ReplyInfo;
import 'package:PiliPlus/utils/color_utils.dart';
import 'package:PiliPlus/utils/reply_utils.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('missing or invalid badge colors fall back to the theme', () {
    for (final value in [null, '', '#', '#XYZ']) {
      expect(ColourUtils.tryParseColor(value), isNull);
    }
    expect(
      ColourUtils.tryParseColor('#12AB34'),
      ColourUtils.parseColor('#12AB34'),
    );
  });

  test('replyCast', () {
    final replyInfo = ReplyUtils.replyCast(_replyHttpJson);

    final memberV2 = replyInfo.memberV2;
    final vip = memberV2.vip;
    final garb = memberV2.garb;
    final basic = memberV2.basic;
    final senior = memberV2.senior;
    final official = memberV2.official;
    final medal = memberV2.medal;

    expect(replyInfo.id, Int64(_rpid));
    expect(replyInfo.mid, Int64(_mid));

    expect(basic.mid, Int64(_mid));
    expect(basic.name, _uname);
    expect(basic.face, _avatar);
    expect(basic.level, Int64(_level));

    expect(senior.isSeniorMember, _is_senior_member);

    expect(official.verifyType, Int64(_official_verify_type));

    expect(vip.type, Int64(_vip_type));
    expect(vip.status, Int64(_vip_status));

    expect(garb.pendantImage, _pendantImage);
    expect(garb.cardImage, _garbImage);
    expect(garb.cardFanColor, _fanNumColor);
    expect(garb.cardNumber, _fanNumDesc);
    expect(garb.fanNumPrefix, _fanNumPrefix);

    expect(medal.name, _medal_name);
    expect(medal.level, Int64(_medal_level));
    expect(medal.colorName, Int64(_medal_color_name));
    expect(medal.colorStart, Int64(_medal_color_start));

    expect(replyInfo.content.message, _message);
    expect(replyInfo.content.pictures.first.imgSrc, _imageUrl);
    expect(replyInfo.replyMessage('正文'), '正文');
  });

  test(
    'replying to a new nested comment uses its V2 name without decorations',
    () {
      final reply = ReplyUtils.replyCast({
        'rpid': _rpid,
        'root': 1,
        'mid': _mid,
        'member': {'uname': _uname, 'avatar': _avatar},
        'content': {'message': _message},
      });
      expect(reply.memberV2.garb.hasPendantImage(), isFalse);
      expect(reply.memberV2.official.hasVerifyType(), isFalse);
      expect(reply.authorBasic.mid, Int64(_mid));
      expect(reply.replyMessage('正文'), ' 回复 @$_uname : 正文');
      reply.member = Member(name: '旧昵称');
      expect(reply.replyMessage('正文'), ' 回复 @$_uname : 正文');
    },
  );

  test(
    'legacy cached comments keep their author without changing the cache',
    () {
      final cached = ReplyInfo(
        root: Int64.ONE,
        member: Member(
          mid: Int64(_mid),
          name: _uname,
          face: _avatar,
          level: Int64(_level),
        ),
      ).writeToBuffer();
      final reply = ReplyInfo.fromBuffer(cached);
      final basic = reply.authorBasic;
      expect(basic.mid, Int64(_mid));
      expect(basic.face, _avatar);
      expect(basic.level, Int64(_level));
      expect(reply.replyMessage('正文'), ' 回复 @$_uname : 正文');
      expect(reply.hasMemberV2(), isFalse);
    },
  );

  test('a missing author does not produce an empty mention', () {
    final reply = ReplyInfo(root: Int64.ONE, mid: Int64(_mid));
    expect(reply.authorBasic.mid, Int64(_mid));
    expect(reply.replyMessage('正文'), '正文');
  });
}

const _rpid = 11111111111;
const _mid = 22222222222;

const _uname = "3333333333333333333";
const _avatar = "4444444444444444444";
const _is_senior_member = 555;
const _level = 66666;

const _official_verify_type = 888888;

const _vip_type = 9999;
const _vip_status = 111222;

const _pendantImage = '7777777777777777';
const _garbImage = 'AAAAAAAAAAAAAAA';
const _fanNumColor = '#BBBBBBB';
const _fanNumDesc = 'CCCCCCCCC';
const _fanNumPrefix = 'DDDDDDDDDDDD';

const _medal_name = 'EEEEEEEEEEEEE';
const _medal_level = 333444;
const _medal_color_name = 555666;
const _medal_color_start = 777888;

const _message = 'IIIIIIIIIIIIII';
const _imageUrl = 'JJJJJJJJJJJJJJJJ';

final _replyHttpJson = {
  "rpid": _rpid,
  "mid": _mid,
  "member": {
    "mid": "$_mid",
    "uname": _uname,
    "avatar": _avatar,
    "is_senior_member": _is_senior_member,
    "level_info": {
      "current_level": _level,
    },
    "pendant": {
      "image": _pendantImage,
    },
    "official_verify": {"type": _official_verify_type},
    "vip": {
      "vipType": _vip_type,
      "vipStatus": _vip_status,
    },
    "user_sailing_v2": {
      "pendant": {
        "image": _pendantImage,
      },
      "card_bg": {
        "image": _garbImage,
        "fan": {
          "color": _fanNumColor,
          "num_desc": _fanNumDesc,
          "num_prefix": _fanNumPrefix,
        },
      },
      "mid": "$_mid",
    },
    'fans_detail': {
      "medal_name": _medal_name,
      "level": _medal_level,
      "medal_color_name": _medal_color_name,
      "medal_color": _medal_color_start,
    },
  },
  "content": {
    "message": _message,
    "members": [],
    "pictures": [
      {
        "img_src": _imageUrl,
      },
    ],
  },
};
