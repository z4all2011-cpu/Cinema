import '../models/break_game_models.dart';

/// بنك أسئلة عربي أصلي 100% لميزة "استراحة" في تطبيق سينما بارتي.
class BreakGameQuestions {
  static const List<DiscussionCardItem> discussionCards = [
    // ===== خفيفة (Light) =====
    DiscussionCardItem(
      id: 'disc_l_01',
      category: DiscussionCategory.light,
      prompt: 'لو فتحنا مقهى صغير سوا، شو الاسم اللي رح تختاره وشو أشهر مشروب فيه؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_02',
      category: DiscussionCategory.light,
      prompt: 'شو السناك اللي مستحيل تحضر فيلم بدونه حتى لو كان آخر الليل؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_03',
      category: DiscussionCategory.light,
      prompt: 'لو قدرت تعيش يوم واحد داخل عالم كرتوني أو لعبة فيديو، أي عالم بتختار؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_04',
      category: DiscussionCategory.light,
      prompt: 'شو أغرب عادة عندك قبل النوم أو أول ما تصحى الصبح؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_05',
      category: DiscussionCategory.light,
      prompt: 'أي مهارة بسيطة بتتمنى تتقنها بيوم واحد بدون تدريب طويل؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_06',
      category: DiscussionCategory.light,
      prompt: 'لو صرت مخرج ليوم واحد، شو نوع الفيلم اللي رح تصوره ومين بطله؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_07',
      category: DiscussionCategory.light,
      prompt: 'شو الصوت أو الريحة اللي فوراً بترجعلك إحساس حلو وذكريات دافية؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_08',
      category: DiscussionCategory.light,
      prompt: 'لو عندك ساعة فاضية كاملة بدون موبايل ولا إنترنت، كيف بتقضيها؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_09',
      category: DiscussionCategory.light,
      prompt: 'شو أكتر إيموجي بتستخدمه يومياً وبيعبر عن شخصيتك؟',
    ),
    DiscussionCardItem(
      id: 'disc_l_10',
      category: DiscussionCategory.light,
      prompt: 'لو ربحنا رحلة بالسيارة لمكان مجهول، مين بيمسك الدركسيون ومين مسؤول عن الأغاني؟',
    ),

    // ===== عميقة (Deep) =====
    DiscussionCardItem(
      id: 'disc_d_01',
      category: DiscussionCategory.deep,
      prompt: 'شو أكتر صفة بتحس إنها بتخلي أي علاقة تدوم وتقوى مع الوقت؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_02',
      category: DiscussionCategory.deep,
      prompt: 'متى آخر مرة حسّيت إنك فخور بحالك فعلاً، حتى لو كان الإنجاز صغير؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_03',
      category: DiscussionCategory.deep,
      prompt: 'شو النصيحة اللي بتحب تعطيها لنفسك قبل خمس سنين؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_04',
      category: DiscussionCategory.deep,
      prompt: 'لما يمر عليك يوم صعب، بتحب حد يسمعك بس ولا يعطيك حلول مباشرة؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_05',
      category: DiscussionCategory.deep,
      prompt: 'شو التفصيل الصغير اللي بيعمله شخص قريب منك وبيغير مزاجك فوراً للأحسن؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_06',
      category: DiscussionCategory.deep,
      prompt: 'شو الحلم المؤجّل اللي لسا بتفكر ترجعله يوم من الأيام؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_07',
      category: DiscussionCategory.deep,
      prompt: 'أي ذكرى مشتركة بيننا بتبتسم كل ما تخطر على بالك؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_08',
      category: DiscussionCategory.deep,
      prompt: 'شو معنى "البيت الدافي" بالنسبة إلك بكلمتين أو ثلاث؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_09',
      category: DiscussionCategory.deep,
      prompt: 'شو أكتر شي بتحسه تغيّر بشخصيتك للأحسن خلال آخر سنة؟',
    ),
    DiscussionCardItem(
      id: 'disc_d_10',
      category: DiscussionCategory.deep,
      prompt: 'لو كتبنا رسالة نفتحها سوا بعد سنتين، شو أول جملة بتحب تكون فيها؟',
    ),

    // ===== بعد الفيلم (After Movie) =====
    DiscussionCardItem(
      id: 'disc_m_01',
      category: DiscussionCategory.afterMovie,
      prompt: 'لو كنت مكان بطل العمل اللي حضرناه، أي قرار كنت رح تغيّره فوراً؟',
    ),
    DiscussionCardItem(
      id: 'disc_m_02',
      category: DiscussionCategory.afterMovie,
      prompt: 'شو المشهد اللي علق براسك أكتر شي، وهل توقعت النهاية؟',
    ),
    DiscussionCardItem(
      id: 'disc_m_03',
      category: DiscussionCategory.afterMovie,
      prompt: 'لو بتعطي الفيلم تقييم من 10 وتلخصه بثلاث كلمات بس، شو بتقول؟',
    ),
    DiscussionCardItem(
      id: 'disc_m_04',
      category: DiscussionCategory.afterMovie,
      prompt: 'أي شخصية بالعمل حسّيتها بتشبهك أو بتشبه شريكك بتصرفاتها؟',
    ),
    DiscussionCardItem(
      id: 'disc_m_05',
      category: DiscussionCategory.afterMovie,
      prompt: 'لو عملوا جزء تاني من هالفيلم، شو بتتمنى يصير فيه؟',
    ),
    DiscussionCardItem(
      id: 'disc_m_06',
      category: DiscussionCategory.afterMovie,
      prompt: 'هل الموسيقى التصويرية والتصوير كانوا بنفس قوة القصة برأيك؟',
    ),
    DiscussionCardItem(
      id: 'disc_m_07',
      category: DiscussionCategory.afterMovie,
      prompt: 'شو نوع الفيلم الجاي اللي لازم نحضره حتى نغيّر جو؟',
    ),
    DiscussionCardItem(
      id: 'disc_m_08',
      category: DiscussionCategory.afterMovie,
      prompt: 'لو قدرت تحذف مشهد واحد أو تضيف حوار واحد للقصة، شو رح يكون؟',
    ),
  ];

  static const List<SecretScenarioItem> secretScenarios = [
    SecretScenarioItem(
      id: 'sec_01',
      prompt: 'سهرة جمعة فاضية تماماً، شو الخطة المثالية برأيك؟',
      options: [
        'ماراثون أفلام مع فشار وقهوة',
        'طلعة عشا بمكان هادي وجديد',
        'تمشية ليلية طويلة وحكي مفتوح',
        'طبخ وجبة جديدة سوا بالبيت',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_02',
      prompt: 'لو انقطعت الكهرباء والإنترنت عن البيت 6 ساعات، شو أول شي بتعمله؟',
      options: [
        'ألعاب ورق أو أسئلة على ضوء شمعة',
        'قعدة على البلكونة مع شاي وحكي',
        'نطلع نتمشى برا لحد ما ترجع',
        'قيلولة طويلة وتعويض نوم',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_03',
      prompt: 'اخترت فيلم وتحمّستله، بس بعد 20 دقيقة طلع ممل جداً… شو بتعمل؟',
      options: [
        'منوقفه فوراً ومنختار غيره',
        'منكمله للآخر بدافع الفضول',
        'منحوله لسهرة تعليقات وضحك عليه',
        'منسرّع المشاهد لحد النهاية',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_04',
      prompt: 'لو معك تذكرة سفر مفاجئة لعطلة نهاية أسبوع، أي جو بتفضّل؟',
      options: [
        'شاطئ بحر وصوت موج',
        'جبل وشتا وكوخ دافي',
        'مدينة قديمة ومقاهي وأسواق شعبية',
        'مغامرة جديدة ومكان ما زرته قبل',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_05',
      prompt: 'لما تختلفوا على اختيار الفيلم اللي رح تحضروه سوا، كيف بتنحل؟',
      options: [
        'قرعة سريعة والحظ يحكم',
        'كل سهرة دور واحد فينا يختار',
        'ندور على فيلم ثالث يعجب الاثنين',
        'نحضر التريلرات ونصوّت للأقوى',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_06',
      prompt: 'شو أكتر مفاجأة بسيطة ممكن تفرحك بنص الأسبوع؟',
      options: [
        'رسالة طويلة حلوة بدون مناسبة',
        'أكلتي المفضلة واصلة لعندي',
        'سهرة فيلم مجهزة بكل تفاصيلها',
        'مشوار عفوي لآخر الليل',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_07',
      prompt: 'لو صار عندك قدرة خارقة واحدة بس أثناء السفر، شو بتختار؟',
      options: [
        'الانتقال الفوري لأي بلد بلحظة',
        'فهم كل لغات العالم تلقائياً',
        'توقيف الوقت بأجمل اللحظات',
        'شنطة سفر ما بتثقل أبداً',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_08',
      prompt: 'لو اكتشفت إن شريكك حضر الحلقة الجديدة من مسلسلكم لحاله… ردة فعلك؟',
      options: [
        'محاكمة فورية وبيعزمني على العشا',
        'بخليه يعيدها معي كأنه أول مرة',
        'بسامحه بشرط ما يحرق ولا ثانية',
        'بحضر حلقتين بدونه انتقاماً لطيفاً',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_09',
      prompt: 'شو أفضل توقيت باليوم بالنسبة إلك للتركيز والمزاج الرايق؟',
      options: [
        'الصبح الباكر مع أول فنجان قهوة',
        'بعد الظهر والجو هادي',
        'وقت الغروب والمغرب',
        'ساعات الليل المتأخرة',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_10',
      prompt: 'لو قررتوا تتعلموا هواية جديدة سوا هالشهر، شو بتختار؟',
      options: [
        'التصوير الفوتوغرافي والمونتاج',
        'الطبخ وتجربة وصفات عالمية',
        'الرياضة والمشي اليومي',
        'لغة جديدة أو آلة موسيقية',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_11',
      prompt: 'لما تتأخروا عن موعد مهم بـ 10 دقائق، شو بيكون تصرفك؟',
      options: [
        'بخبرهم فوراً وبعتذر بكل هدوء',
        'بتوتر وبسرّع كل خطوة',
        'بضحك وبحاول ألطّف الجو',
        'بغيّر الخطة لخيار أقرب وأسرع',
      ],
    ),
    SecretScenarioItem(
      id: 'sec_12',
      prompt: 'شو الهدية اللي بتضل عالقة ببالك أكتر من غيرها؟',
      options: [
        'شي مصنوع باليد أو مكتوب بخط اليد',
        'تجربة حلوة نعيشها سوا',
        'غرض عملي كنت فعلاً محتاجه',
        'تفصيل صغير يدل إنك متذكر كلامي',
      ],
    ),
  ];

  static const List<WhosLikelyItem> whosLikelyPrompts = [
    WhosLikelyItem(id: 'wl_01', prompt: 'مين فينا بينام بنص الفيلم أول؟'),
    WhosLikelyItem(id: 'wl_02', prompt: 'مين فينا بياخد وقت أطول وهو يختار شو نحضر؟'),
    WhosLikelyItem(id: 'wl_03', prompt: 'مين فينا بيتأثر أكتر بالنهايات الدرامية؟'),
    WhosLikelyItem(id: 'wl_04', prompt: 'مين فينا بيحكي تعليقات مضحكة أثناء المشاهدة؟'),
    WhosLikelyItem(id: 'wl_05', prompt: 'مين فينا بيحفظ أسماء الممثلين والأفلام أسرع؟'),
    WhosLikelyItem(id: 'wl_06', prompt: 'مين فينا بيخلّص الفشار قبل ما يخلص التتر؟'),
    WhosLikelyItem(id: 'wl_07', prompt: 'مين فينا بيتأخر أكتر وهو يجهّز قبل الطلعة؟'),
    WhosLikelyItem(id: 'wl_08', prompt: 'مين فينا بيخطط للرحلات والمواعيد بدقة؟'),
    WhosLikelyItem(id: 'wl_09', prompt: 'مين فينا بيضحك بالمواقف الجدية بدون ما يمسك حاله؟'),
    WhosLikelyItem(id: 'wl_10', prompt: 'مين فينا بيخمن نهاية الفيلم صح من أول ربع ساعة؟'),
    WhosLikelyItem(id: 'wl_11', prompt: 'مين فينا بيقول "بس حلقة واحدة وبننام" وبنكمل ثلاث حلقات؟'),
    WhosLikelyItem(id: 'wl_12', prompt: 'مين فينا بيتذكر التواريخ والمناسبات الصغيرة أولاً؟'),
  ];

  static List<DiscussionCardItem> discussionByCategory(DiscussionCategory category) =>
      discussionCards.where((c) => c.category == category).toList(growable: false);

  static DiscussionCardItem? findDiscussion(String id) {
    for (final item in discussionCards) {
      if (item.id == id) return item;
    }
    return null;
  }

  static SecretScenarioItem? findScenario(String id) {
    for (final item in secretScenarios) {
      if (item.id == id) return item;
    }
    return null;
  }

  static WhosLikelyItem? findWhosLikely(String id) {
    for (final item in whosLikelyPrompts) {
      if (item.id == id) return item;
    }
    return null;
  }
}
