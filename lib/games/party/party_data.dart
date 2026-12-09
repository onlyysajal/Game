/// Rich offline datasets for all 15 Party & Multiplayer games.
library party_data;

/// A prompt used by Charades and Quick Draw.
class PartyPrompt {
  const PartyPrompt(this.word, this.category);

  final String word;
  final String category;
}

/// A Taboo-style Forbidden Words card with 3 banned clue words.
class TabooCard {
  const TabooCard(this.word, this.forbidden);

  final String word;
  final List<String> forbidden;
}

/// An offline Emoji Decode puzzle with 1 correct answer and 3 distractors.
class EmojiRiddle {
  const EmojiRiddle(
    this.emojis,
    this.answer,
    this.distractors, [
    this.category = 'General',
  ]);

  final String emojis;
  final String answer;
  final List<String> distractors;
  final String category;
}

/// An offline multiple-choice Trivia Blitz question.
class TriviaQuestion {
  const TriviaQuestion(
    this.question,
    this.options,
    this.correctIndex,
    this.category,
  );

  final String question;
  final List<String> options;
  final int correctIndex;
  final String category;
}

/// Syllable prompt and sample words for Pass the Bomb (used by Bot & hints).
class BombSyllable {
  const BombSyllable(this.syllable, this.sampleWords);

  final String syllable;
  final List<String> sampleWords;
}

/// Offline party datasets across Charades, Quick Draw, Taboo, Truth or Dare,
/// Emoji Decode, Pass the Bomb, and Trivia Blitz.
abstract final class PartyData {
  // ---------------------------------------------------------------------------
  // 1. CHARADES & QUICK DRAW PROMPTS (72 across 6 categories)
  // ---------------------------------------------------------------------------
  static const List<PartyPrompt> charadesPrompts = <PartyPrompt>[
    // Animals (12)
    PartyPrompt('Penguin', 'Animals'),
    PartyPrompt('Kangaroo', 'Animals'),
    PartyPrompt('Octopus', 'Animals'),
    PartyPrompt('Flamingo', 'Animals'),
    PartyPrompt('Chameleon', 'Animals'),
    PartyPrompt('Elephant', 'Animals'),
    PartyPrompt('Butterfly', 'Animals'),
    PartyPrompt('Crocodile', 'Animals'),
    PartyPrompt('Hedgehog', 'Animals'),
    PartyPrompt('Peacock', 'Animals'),
    PartyPrompt('Squirrel', 'Animals'),
    PartyPrompt('Jellyfish', 'Animals'),

    // Actions (12)
    PartyPrompt('Skateboarding', 'Actions'),
    PartyPrompt('Juggling', 'Actions'),
    PartyPrompt('Sleepwalking', 'Actions'),
    PartyPrompt('Fishing', 'Actions'),
    PartyPrompt('Tightrope Walking', 'Actions'),
    PartyPrompt('Flipping Pancakes', 'Actions'),
    PartyPrompt('Scuba Diving', 'Actions'),
    PartyPrompt('Surfing', 'Actions'),
    PartyPrompt('Rock Climbing', 'Actions'),
    PartyPrompt('Sneezing', 'Actions'),
    PartyPrompt('Taking a Selfie', 'Actions'),
    PartyPrompt('Playing Air Guitar', 'Actions'),

    // Objects (12)
    PartyPrompt('Umbrella', 'Objects'),
    PartyPrompt('Telescope', 'Objects'),
    PartyPrompt('Trampoline', 'Objects'),
    PartyPrompt('Vacuum Cleaner', 'Objects'),
    PartyPrompt('Alarm Clock', 'Objects'),
    PartyPrompt('Boomerang', 'Objects'),
    PartyPrompt('Roller Coaster', 'Objects'),
    PartyPrompt('Compass', 'Objects'),
    PartyPrompt('Sandcastle', 'Objects'),
    PartyPrompt('Headphones', 'Objects'),
    PartyPrompt('Skateboard', 'Objects'),
    PartyPrompt('Hot Air Balloon', 'Objects'),

    // Food & Drink (12)
    PartyPrompt('Spaghetti', 'Food'),
    PartyPrompt('Watermelon', 'Food'),
    PartyPrompt('Popcorn', 'Food'),
    PartyPrompt('Ice Cream Cone', 'Food'),
    PartyPrompt('Sushi Roll', 'Food'),
    PartyPrompt('Taco', 'Food'),
    PartyPrompt('Birthday Cake', 'Food'),
    PartyPrompt('Pretzel', 'Food'),
    PartyPrompt('Pineapple', 'Food'),
    PartyPrompt('Bubble Tea', 'Food'),
    PartyPrompt('Croissant', 'Food'),
    PartyPrompt('Grilled Cheese', 'Food'),

    // Characters & Roles (12)
    PartyPrompt('Astronaut', 'Characters'),
    PartyPrompt('Firefighter', 'Characters'),
    PartyPrompt('Magician', 'Characters'),
    PartyPrompt('Detective', 'Characters'),
    PartyPrompt('Pirate', 'Characters'),
    PartyPrompt('Ninja', 'Characters'),
    PartyPrompt('Chef', 'Characters'),
    PartyPrompt('Superhero', 'Characters'),
    PartyPrompt('Robot', 'Characters'),
    PartyPrompt('Lifeguard', 'Characters'),
    PartyPrompt('Wizard', 'Characters'),
    PartyPrompt('DJ', 'Characters'),

    // Places & Events (12)
    PartyPrompt('Campfire', 'Places'),
    PartyPrompt('Lighthouse', 'Places'),
    PartyPrompt('Haunted House', 'Places'),
    PartyPrompt('Bowling Alley', 'Places'),
    PartyPrompt('Treehouse', 'Places'),
    PartyPrompt('Submarine', 'Places'),
    PartyPrompt('Snowman', 'Places'),
    PartyPrompt('Volcano', 'Places'),
    PartyPrompt('Ferris Wheel', 'Places'),
    PartyPrompt('Library', 'Places'),
    PartyPrompt('Space Station', 'Places'),
    PartyPrompt('Waterfall', 'Places'),
  ];

  // ---------------------------------------------------------------------------
  // 2. TABOO FORBIDDEN WORDS CARDS (50 cards)
  // ---------------------------------------------------------------------------
  static const List<TabooCard> tabooCards = <TabooCard>[
    TabooCard('Pizza', <String>['Cheese', 'Slice', 'Oven']),
    TabooCard('Smartphone', <String>['Call', 'Screen', 'App']),
    TabooCard('Rainbow', <String>['Colors', 'Rain', 'Sky']),
    TabooCard('Astronaut', <String>['Space', 'Moon', 'Rocket']),
    TabooCard('Chocolate', <String>['Sweet', 'Cocoa', 'Candy']),
    TabooCard('Bicycle', <String>['Wheels', 'Pedal', 'Ride']),
    TabooCard('Hospital', <String>['Doctor', 'Sick', 'Nurse']),
    TabooCard('Volcano', <String>['Lava', 'Erupt', 'Mountain']),
    TabooCard('Library', <String>['Books', 'Quiet', 'Read']),
    TabooCard('Birthday', <String>['Cake', 'Candles', 'Party']),
    TabooCard('Submarine', <String>['Ocean', 'Underwater', 'Boat']),
    TabooCard('Camera', <String>['Photo', 'Picture', 'Lens']),
    TabooCard('Sunglasses', <String>['Sun', 'Eyes', 'Dark']),
    TabooCard('Coffee', <String>['Mug', 'Caffeine', 'Morning']),
    TabooCard('Basketball', <String>['Hoop', 'Dribble', 'Court']),
    TabooCard('Snowman', <String>['Winter', 'Carrot', 'Cold']),
    TabooCard('Telescope', <String>['Stars', 'Look', 'Planet']),
    TabooCard('Compass', <String>['North', 'Direction', 'Map']),
    TabooCard('Fireworks', <String>['Sky', 'Explosion', 'Night']),
    TabooCard('Guitar', <String>['Strings', 'Music', 'Strum']),
    TabooCard('Passport', <String>['Travel', 'Airport', 'Country']),
    TabooCard('Sandwich', <String>['Bread', 'Lunch', 'Slice']),
    TabooCard('Waterfall', <String>['River', 'Drop', 'Splash']),
    TabooCard('Umbrella', <String>['Rain', 'Wet', 'Open']),
    TabooCard('Microwave', <String>['Heat', 'Kitchen', 'Food']),
    TabooCard('Detective', <String>['Clue', 'Mystery', 'Solve']),
    TabooCard('Pirate', <String>['Ship', 'Treasure', 'Patch']),
    TabooCard('Roller Coaster', <String>['Ride', 'Track', 'Theme Park']),
    TabooCard('Backpack', <String>['School', 'Bag', 'Shoulders']),
    TabooCard('Keyboard', <String>['Type', 'Keys', 'Computer']),
    TabooCard('Dinosaur', <String>['Extinct', 'Fossil', 'Rex']),
    TabooCard('Popcorn', <String>['Movie', 'Butter', 'Corn']),
    TabooCard('Mirror', <String>['Reflection', 'Glass', 'Look']),
    TabooCard('Headphones', <String>['Ears', 'Music', 'Listen']),
    TabooCard('Elevator', <String>['Up', 'Floor', 'Button']),
    TabooCard('Penguin', <String>['Ice', 'Bird', 'Swim']),
    TabooCard('Lighthouse', <String>['Beach', 'Light', 'Ship']),
    TabooCard('Toothbrush', <String>['Teeth', 'Paste', 'Clean']),
    TabooCard('Helicopter', <String>['Fly', 'Blades', 'Sky']),
    TabooCard('Campfire', <String>['Wood', 'Marshmallow', 'Tent']),
    TabooCard('Calendar', <String>['Days', 'Month', 'Date']),
    TabooCard('Trampoline', <String>['Jump', 'Bounce', 'Spring']),
    TabooCard('Diamond', <String>['Ring', 'Gem', 'Expensive']),
    TabooCard('Skateboard', <String>['Wheels', 'Trick', 'Board']),
    TabooCard('Pancake', <String>['Breakfast', 'Syrup', 'Flat']),
    TabooCard('Alarm Clock', <String>['Wake', 'Morning', 'Ring']),
    TabooCard('Scarf', <String>['Neck', 'Winter', 'Warm']),
    TabooCard('Pyramid', <String>['Egypt', 'Triangle', 'Sand']),
    TabooCard('Cactus', <String>['Desert', 'Spikes', 'Plant']),
    TabooCard('Whistle', <String>['Blow', 'Referee', 'Sound']),
  ];

  // ---------------------------------------------------------------------------
  // 3. CLEAN TRUTH PROMPTS (48) & DARE PROMPTS (48)
  // ---------------------------------------------------------------------------
  static const List<String> truthPrompts = <String>[
    'What is the funniest misunderstanding you have ever had?',
    'What is a secret talent you have that few people know about?',
    'Which movie or cartoon made you laugh the hardest recently?',
    'What is the weirdest food combination you actually enjoy?',
    'If you could master any skill overnight, what would it be?',
    'What is the most embarrassing song on your playlist?',
    'Have you ever blamed a sibling or friend for something silly you did?',
    'What is the strangest dream you remember having?',
    'If you could swap lives with any fictional character for a day, who?',
    'What was your favorite childhood toy or game?',
    'What is the longest you have ever stayed up playing a game?',
    'Which household chore do you secretly dislike the most?',
    'What is an impulse snack you can never say no to?',
    'If you could travel to any era in history, where would you go?',
    'What is the funniest autocorrect fail you have ever sent?',
    'Who in this room would survive the longest in a zombie movie?',
    'What is a hobby you started and immediately quit?',
    'If you had to eat only one meal for a week, what would you choose?',
    'What is the worst haircut or fashion trend you ever tried?',
    'Have you ever waved back at someone who was waving behind you?',
    'What is the nicest surprise someone has ever planned for you?',
    'Which board game brings out your most competitive side?',
    'What is a movie everyone loves that you secretly find overrated?',
    'If you could rename yourself for a day, what name would you pick?',
    'What is the clumsiest thing you have done in public?',
    'Who in this group makes the best teammate in trivia?',
    'What is the most random fact stored in your brain right now?',
    'If you won a tiny trophy right now, what would it be awarded for?',
    'What is a fear you had as a kid that seems funny today?',
    'Have you ever laughed at a totally inappropriate quiet moment?',
    'What is your go-to karaoke or shower-singing song?',
    'If you opened a themed restaurant, what would the theme be?',
    'What is the longest road trip or flight you have ever taken?',
    'Which superpower sounds awesome but would actually be inconvenient?',
    'What is the best gift you have ever given someone else?',
    'Have you ever forgotten why you walked into a room three times in a row?',
    'If animals could talk, which animal would be the funniest?',
    'What is a rule you always bend when playing board games?',
    'What is your all-time favorite comfort snack at midnight?',
    'Who in this room is most likely to become a game show host?',
    'What is a trend you swore you would never join, then joined anyway?',
    'If you had to teach a 10-minute class with zero prep, what topic?',
    'What is the most memorable vacation moment you have had?',
    'What fictional universe would be the safest to live in?',
    'Have you ever accidentally called a teacher or boss "Mom" or "Dad"?',
    'What is the weirdest nickname anyone has ever called you?',
    'Which sport looks way harder than people think it is?',
    'What is one thing on your bucket list for this year?',
  ];

  static const List<String> darePrompts = <String>[
    'Do your best robot dance for 10 seconds without smiling.',
    'Speak in a dramatic movie-trailer voice until your next turn.',
    'Balance on one foot while reciting the alphabet backwards from Z to P.',
    'Act out making a giant invisible pizza from dough to bite.',
    'Give the player on your left an over-the-top sports announcer intro.',
    'Hold a plank or wall-sit for 15 seconds while humming a tune.',
    'Describe your favorite food using only sound effects and gestures.',
    'Do your best impression of a news anchor reporting on lost socks.',
    'Keep a completely straight face while everyone tries to make you laugh for 15s.',
    'Pretend to be a flight attendant giving safety instructions for a sofa.',
    'Spell your full name in the air using only your elbow.',
    'Give a 20-second acceptance speech for winning "Best Napper."',
    'Do 10 jumping jacks while counting out loud like a countdown rocket.',
    'Imitate your favorite animal until someone in the room guesses it.',
    'Talk without using the letter "E" for your next two sentences.',
    'Walk across the room in slow motion like an action-movie hero.',
    'Compliment every player in the room with a different adjective.',
    'Pretend your phone or hand is a walkie-talkie and call in a snack order.',
    'Balance a small safe object on your head for 10 seconds.',
    'Mime being trapped inside an invisible shrinking box.',
    'Sing the chorus of a nursery rhyme in an opera voice.',
    'Do your best superhero landing pose and hold it for 5 seconds.',
    'Give a dramatic 15-second review of the nearest chair.',
    'Clap a rhythm and make everyone echo it back accurately.',
    'Pretend you are swimming through thick pudding across the room.',
    'Tell a 3-sentence story using at least 4 random objects you can see.',
    'Act like a chef furiously plating a 5-star dish made of air.',
    'Make up a 4-line rap about the game you are playing right now.',
    'Freeze in a funny statue pose until the next player finishes their turn.',
    'High-five every player in the room using only your non-dominant hand.',
    'Pretend to ride an invisible roller coaster for 10 seconds.',
    'Do an excited unboxing video of an imaginary potato.',
    'Speak only in questions until someone catches you or your turn ends.',
    'Demonstrate how a penguin tries to play basketball.',
    'Draw a smiley face in the air using both hands at once.',
    'Stand up and bow dramatically as if finishing a Broadway musical.',
    'Pretend you are a sleepy sloth ordering fast food.',
    'Count from 1 to 20 replacing every multiple of 3 with "BEEP!"',
    'Act out winning the Olympic gold medal in synchronized yawning.',
    'Narrate everything the player to your right is doing for 15 seconds.',
    'Mime walking a very energetic invisible dog on a leash.',
    'Give a weather forecast predicting a storm of falling tacos.',
    'Hop like a kangaroo in a small circle three times.',
    'Pretend you are a museum tour guide explaining a blank wall.',
    'Do 5 squats while cheering yourself on like a stadium crowd.',
    'Make your best dramatic gasp and point at nothing for 5 seconds.',
    'Pretend to play a tiny invisible violin during someone else\'s story.',
    'Do a victory lap around your chair in complete silence.',
  ];

  // ---------------------------------------------------------------------------
  // 4. EMOJI DECODE RIDDLES (55 puzzles)
  // ---------------------------------------------------------------------------
  static const List<EmojiRiddle> emojiRiddles = <EmojiRiddle>[
    EmojiRiddle('🦁👑', 'The Lion King', <String>['Jungle Book', 'Tiger King', 'Madagascar'], 'Movies'),
    EmojiRiddle('🕷️🧑', 'Spider-Man', <String>['Ant-Man', 'Batman', 'Iron Man'], 'Movies'),
    EmojiRiddle('❄️👸⛄', 'Frozen', <String>['Snow White', 'Ice Age', 'Brave'], 'Movies'),
    EmojiRiddle('🚢🧊💔', 'Titanic', <String>['Poseidon', 'Moana', 'Cast Away'], 'Movies'),
    EmojiRiddle('🦖🌴🚙', 'Jurassic Park', <String>['King Kong', 'Godzilla', 'Jumanji'], 'Movies'),
    EmojiRiddle('🎈🏠👴', 'Up', <String>['Inside Out', 'Coco', 'Soul'], 'Movies'),
    EmojiRiddle('🔍🐠🌊', 'Finding Nemo', <String>['Shark Tale', 'Little Mermaid', 'Aquaman'], 'Movies'),
    EmojiRiddle('🧙‍♂️💍🌋', 'Lord of the Rings', <String>['Harry Potter', 'Narnia', 'Merlin'], 'Movies'),
    EmojiRiddle('⚡👓🏰', 'Harry Potter', <String>['Percy Jackson', 'Doctor Strange', 'Matilda'], 'Movies'),
    EmojiRiddle('👻🚫🔫', 'Ghostbusters', <String>['Beetlejuice', 'Casper', 'Scooby-Doo'], 'Movies'),
    EmojiRiddle('🤖🌱🚀', 'WALL-E', <String>['Big Hero 6', 'Transformers', 'Astro Boy'], 'Movies'),
    EmojiRiddle('🐀👨‍🍳🍲', 'Ratatouille', <String>['Chef', 'Cloudy Meatballs', 'Garfield'], 'Movies'),
    EmojiRiddle('🏎️⚡🏁', 'Cars', <String>['Turbo', 'Speed Racer', 'Ford v Ferrari'], 'Movies'),
    EmojiRiddle('🧸🤠🚀', 'Toy Story', <String>['Monsters Inc', 'Lego Movie', 'Paddington'], 'Movies'),
    EmojiRiddle('🦈🌊🏊', 'Jaws', <String>['The Meg', 'Deep Blue Sea', 'Life of Pi'], 'Movies'),
    EmojiRiddle('🦇🃏🌃', 'The Dark Knight', <String>['Joker', 'Watchmen', 'Daredevil'], 'Movies'),
    EmojiRiddle('🐼🥋🍜', 'Kung Fu Panda', <String>['Karate Kid', 'Mulan', 'Raya'], 'Movies'),
    EmojiRiddle('🌙👽🚲', 'E.T.', <String>['Star Wars', 'Men in Black', 'Wall-E'], 'Movies'),
    EmojiRiddle('🏴‍☠️🧭💎', 'Pirates of the Caribbean', <String>['Treasure Planet', 'Hook', 'Peter Pan'], 'Movies'),
    EmojiRiddle('🎸💀🌺', 'Coco', <String>['Encanto', 'Book of Life', 'Sing'], 'Movies'),

    // Foods & Everyday Things
    EmojiRiddle('🔥🐕', 'Hot Dog', <String>['Chili Pepper', 'Fire Pup', 'Burger'], 'Food'),
    EmojiRiddle('🍍🍕', 'Hawaiian Pizza', <String>['Fruit Salad', 'Cheese Pie', 'Taco'], 'Food'),
    EmojiRiddle('🧈🪰', 'Butterfly', <String>['Dragonfly', 'Honeybee', 'Firefly'], 'Wordplay'),
    EmojiRiddle('🔥🪰', 'Firefly', <String>['Glowworm', 'Butterfly', 'Ladybug'], 'Wordplay'),
    EmojiRiddle('⭐🐟', 'Starfish', <String>['Sunfish', 'Goldfish', 'Clownfish'], 'Animals'),
    EmojiRiddle('🔑BOARD', 'Keyboard', <String>['Keychain', 'Scoreboard', 'Chalkboard'], 'Tech'),
    EmojiRiddle('🌞🌸', 'Sunflower', <String>['Dandelion', 'Marigold', 'Daisy'], 'Nature'),
    EmojiRiddle('🌧️🏹', 'Rainbow', <String>['Thunderstorm', 'Waterfalls', 'Dewdrop'], 'Nature'),
    EmojiRiddle('❄️👨', 'Snowman', <String>['Iceberg', 'Polar Bear', 'Santa'], 'Winter'),
    EmojiRiddle('🌙💡', 'Moonlight', <String>['Flashlight', 'Starlight', 'Sunrise'], 'Nature'),
    EmojiRiddle('🥞🍁', 'Pancakes & Syrup', <String>['Waffles', 'French Toast', 'Muffin'], 'Food'),
    EmojiRiddle('🍿🎬', 'Movie Night', <String>['Circus Show', 'Stage Play', 'Concert'], 'Lifestyle'),
    EmojiRiddle('☕⏰', 'Morning Coffee', <String>['Tea Time', 'Lunch Break', 'Night Owl'], 'Lifestyle'),
    EmojiRiddle('📚🐛', 'Bookworm', <String>['Librarian', 'Professor', 'Storyteller'], 'Wordplay'),
    EmojiRiddle('🏀👟', 'Basketball', <String>['Volleyball', 'Tennis', 'Track'], 'Sports'),
    EmojiRiddle('⛺🔥🍡', 'Camping', <String>['Picnic', 'Hiking', 'Barbecue'], 'Lifestyle'),
    EmojiRiddle('🎂🕯️🎁', 'Birthday Party', <String>['Wedding', 'Graduation', 'New Year'], 'Events'),
    EmojiRiddle('🚀🌕👨‍🚀', 'Moon Landing', <String>['Solar Eclipse', 'Comet', 'Star Gazing'], 'Space'),
    EmojiRiddle('🌍🌡️', 'Global Warming', <String>['Earthquake', 'Forecast', 'Summer Heat'], 'Science'),
    EmojiRiddle('🧠⚡', 'Brainstorm', <String>['Headache', 'Daydream', 'Memory'], 'Idioms'),
    EmojiRiddle('⏰💣', 'Time Bomb', <String>['Alarm Clock', 'Stopwatch', 'Timer'], 'Wordplay'),
    EmojiRiddle('🍰🚶', 'Piece of Cake', <String>['Bakery Walk', 'Sweet Tooth', 'Cupcake'], 'Idioms'),
    EmojiRiddle('🐱😴', 'Cat Nap', <String>['Night Owl', 'Sleepwalk', 'Lazy Dog'], 'Idioms'),
    EmojiRiddle('🐷🏦', 'Piggy Bank', <String>['Farm Vault', 'Coin Purse', 'Gold Mine'], 'Objects'),
    EmojiRiddle('🍏🥧', 'Apple Pie', <String>['Fruit Tart', 'Cherry Cake', 'Cinnamon Roll'], 'Food'),
    EmojiRiddle('🧊☕', 'Iced Coffee', <String>['Hot Cocoa', 'Milkshake', 'Espresso'], 'Food'),
    EmojiRiddle('🎧🎮', 'Gaming Session', <String>['Podcast', 'DJ Set', 'Karaoke'], 'Tech'),
    EmojiRiddle('🐝🍯', 'Honeybee', <String>['Wasp', 'Beetle', 'Ant'], 'Animals'),
    EmojiRiddle('🌊🏄', 'Surfing', <String>['Sailing', 'Kayaking', 'Diving'], 'Sports'),
    EmojiRiddle('🌋🔥', 'Volcanic Eruption', <String>['Forest Fire', 'Desert Sun', 'Bonfire'], 'Nature'),
    EmojiRiddle('🎸⚡', 'Electric Guitar', <String>['Drum Solo', 'Violin', 'Piano'], 'Music'),
    EmojiRiddle('👑🐝', 'Queen Bee', <String>['Honeycomb', 'King Cobra', 'Emperor'], 'Idioms'),
    EmojiRiddle('🦉🌙', 'Night Owl', <String>['Early Bird', 'Sleepyhead', 'Dreamer'], 'Idioms'),
    EmojiRiddle('🧊⛏️💎', 'Minecraft', <String>['Terraria', 'Roblox', 'Fortnite'], 'Games'),
    EmojiRiddle('🍄⭐🐢', 'Super Mario', <String>['Sonic', 'Zelda', 'Kirby'], 'Games'),
  ];

  // ---------------------------------------------------------------------------
  // 5. PASS THE BOMB SYLLABLES (36)
  // ---------------------------------------------------------------------------
  static const List<BombSyllable> bombSyllables = <BombSyllable>[
    BombSyllable('TR', <String>['Train', 'Tree', 'Treasure', 'Track', 'Trick']),
    BombSyllable('ST', <String>['Star', 'Stone', 'Street', 'Storm', 'Story']),
    BombSyllable('AN', <String>['Anchor', 'Angel', 'Animal', 'Planet', 'Banana']),
    BombSyllable('CH', <String>['Chair', 'Cheese', 'Rocket', 'Bench', 'Chapter']),
    BombSyllable('BL', <String>['Blue', 'Blanket', 'Blizzard', 'Block', 'Bubble']),
    BombSyllable('PR', <String>['Prize', 'Prince', 'Present', 'Print', 'Promise']),
    BombSyllable('CR', <String>['Crown', 'Crystal', 'Crayon', 'Cross', 'Create']),
    BombSyllable('FL', <String>['Flame', 'Flower', 'Flight', 'Float', 'Flash']),
    BombSyllable('GR', <String>['Green', 'Grape', 'Gravity', 'Grand', 'Ground']),
    BombSyllable('SP', <String>['Space', 'Spark', 'Spider', 'Spoon', 'Spring']),
    BombSyllable('BR', <String>['Bread', 'Bridge', 'Bright', 'Brush', 'Breeze']),
    BombSyllable('CL', <String>['Cloud', 'Clock', 'Climb', 'Clear', 'Class']),
    BombSyllable('DR', <String>['Dream', 'Dragon', 'Drink', 'Drive', 'Drum']),
    BombSyllable('FR', <String>['Fruit', 'Friend', 'Freeze', 'Frame', 'Fresh']),
    BombSyllable('GL', <String>['Glass', 'Globe', 'Glow', 'Glove', 'Glider']),
    BombSyllable('PL', <String>['Plant', 'Planet', 'Plate', 'Play', 'Plus']),
    BombSyllable('SH', <String>['Shadow', 'Shell', 'Ship', 'Shine', 'Shoes']),
    BombSyllable('SK', <String>['Skate', 'Sky', 'Sketch', 'Skill', 'Skip']),
    BombSyllable('SL', <String>['Slide', 'Sleep', 'Slice', 'Slope', 'Silver']),
    BombSyllable('SM', <String>['Smile', 'Smart', 'Smoke', 'Smooth', 'Small']),
    BombSyllable('SN', <String>['Snake', 'Snow', 'Snack', 'Snap', 'Sneeze']),
    BombSyllable('SW', <String>['Swim', 'Sweet', 'Swing', 'Swift', 'Switch']),
    BombSyllable('TH', <String>['Thunder', 'Think', 'Three', 'Earth', 'Path']),
    BombSyllable('AR', <String>['Arrow', 'Artist', 'Garden', 'Market', 'Spark']),
    BombSyllable('ER', <String>['River', 'Tiger', 'Paper', 'Silver', 'Summer']),
    BombSyllable('IN', <String>['Window', 'Winter', 'Penguin', 'Train', 'Mountain']),
    BombSyllable('ON', <String>['Lemon', 'Dragon', 'Button', 'Season', 'Beacon']),
    BombSyllable('OR', <String>['Orange', 'Forest', 'Mirror', 'Storm', 'Corner']),
    BombSyllable('AL', <String>['Animal', 'Signal', 'Crystal', 'Falcon', 'Metal']),
    BombSyllable('AT', <String>['Water', 'Planet', 'Pirate', 'Crate', 'Battery']),
    BombSyllable('EN', <String>['Engine', 'Pencil', 'Garden', 'Chicken', 'Kitchen']),
    BombSyllable('ES', <String>['Forest', 'Chest', 'Rescue', 'Desert', 'Contest']),
    BombSyllable('IT', <String>['Guitar', 'Kitten', 'Orbit', 'Spirit', 'Rabbit']),
    BombSyllable('OT', <String>['Robot', 'Pilot', 'Carrot', 'Bottle', 'Rocket']),
    BombSyllable('UN', <String>['Sunset', 'Tunnel', 'Thunder', 'Jungle', 'Fortune']),
    BombSyllable('QU', <String>['Queen', 'Quick', 'Quiet', 'Quest', 'Square']),
  ];

  // ---------------------------------------------------------------------------
  // 6. TRIVIA BLITZ QUESTIONS (90 verified offline questions)
  // ---------------------------------------------------------------------------
  static const List<TriviaQuestion> triviaQuestions = <TriviaQuestion>[
    // Science & Space (24)
    TriviaQuestion(
      'Which planet in our solar system has the most moons confirmed?',
      <String>['Jupiter', 'Saturn', 'Uranus', 'Neptune'],
      1,
      'Space',
    ),
    TriviaQuestion(
      'What is the chemical symbol for Gold?',
      <String>['Gd', 'Ag', 'Au', 'Go'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'Roughly how long does light from the Sun take to reach Earth?',
      <String>['8 seconds', '8 minutes', '8 hours', '8 days'],
      1,
      'Space',
    ),
    TriviaQuestion(
      'Which gas makes up about 78% of Earth\'s atmosphere?',
      <String>['Oxygen', 'Carbon Dioxide', 'Nitrogen', 'Argon'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'What is the hardest naturally occurring mineral on Earth?',
      <String>['Quartz', 'Topaz', 'Diamond', 'Corundum'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'Which planet rotates on its side at an axial tilt of about 98 degrees?',
      <String>['Venus', 'Uranus', 'Mars', 'Mercury'],
      1,
      'Space',
    ),
    TriviaQuestion(
      'How many bones does an adult human body normally have?',
      <String>['186', '206', '226', '256'],
      1,
      'Science',
    ),
    TriviaQuestion(
      'What part of the cell is known as the powerhouse because it generates ATP?',
      <String>['Nucleus', 'Ribosome', 'Mitochondria', 'Golgi apparatus'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'Which planet is the hottest in our solar system due to a dense CO2 atmosphere?',
      <String>['Mercury', 'Venus', 'Mars', 'Jupiter'],
      1,
      'Space',
    ),
    TriviaQuestion(
      'What is the boiling point of water at standard sea-level pressure?',
      <String>['90°C', '100°C', '110°C', '120°C'],
      1,
      'Science',
    ),
    TriviaQuestion(
      'Which blood type is known as the universal red-cell donor?',
      <String>['AB Positive', 'O Negative', 'A Positive', 'B Negative'],
      1,
      'Science',
    ),
    TriviaQuestion(
      'What is the largest moon of Saturn?',
      <String>['Europa', 'Ganymede', 'Titan', 'Triton'],
      2,
      'Space',
    ),
    TriviaQuestion(
      'Which subatomic particle carries a negative electric charge?',
      <String>['Proton', 'Neutron', 'Electron', 'Photon'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'What force keeps planets in orbit around the Sun?',
      <String>['Magnetism', 'Gravity', 'Friction', 'Static'],
      1,
      'Space',
    ),
    TriviaQuestion(
      'Which metal is liquid at standard room temperature?',
      <String>['Gallium', 'Mercury', 'Lead', 'Sodium'],
      1,
      'Science',
    ),
    TriviaQuestion(
      'How many teeth does a typical adult human have (including wisdom teeth)?',
      <String>['28', '30', '32', '34'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'What is the name of the galaxy that contains our solar system?',
      <String>['Andromeda', 'Milky Way', 'Sombrero', 'Whirlpool'],
      1,
      'Space',
    ),
    TriviaQuestion(
      'Which vitamin is primarily produced when human skin is exposed to sunlight?',
      <String>['Vitamin A', 'Vitamin C', 'Vitamin D', 'Vitamin K'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'Sound travels fastest through which medium?',
      <String>['Vacuum', 'Air', 'Water', 'Steel'],
      3,
      'Science',
    ),
    TriviaQuestion(
      'What unit is used to measure electrical resistance?',
      <String>['Volt', 'Ampere', 'Ohm', 'Watt'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'Which dwarf planet is located in the asteroid belt between Mars and Jupiter?',
      <String>['Pluto', 'Ceres', 'Eris', 'Makemake'],
      1,
      'Space',
    ),
    TriviaQuestion(
      'What phenomenon causes the sky to appear blue during a clear day?',
      <String>['Rayleigh scattering', 'Doppler effect', 'Refraction', 'Nuclear fusion'],
      0,
      'Science',
    ),
    TriviaQuestion(
      'Which organ in the human body produces insulin?',
      <String>['Liver', 'Kidney', 'Pancreas', 'Spleen'],
      2,
      'Science',
    ),
    TriviaQuestion(
      'What is the approximate speed of light in a vacuum?',
      <String>['30,000 km/s', '300,000 km/s', '3,000,000 km/s', '3,000 km/s'],
      1,
      'Space',
    ),

    // Geography & World (18)
    TriviaQuestion(
      'What is the smallest independent country in the world by area?',
      <String>['Monaco', 'San Marino', 'Vatican City', 'Liechtenstein'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'Which river flows through Cairo, Egypt?',
      <String>['Amazon', 'Nile', 'Danube', 'Tigris'],
      1,
      'Geography',
    ),
    TriviaQuestion(
      'Which country has the longest coastline in the world?',
      <String>['Russia', 'Indonesia', 'Canada', 'Australia'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'What is the capital city of Australia?',
      <String>['Sydney', 'Melbourne', 'Canberra', 'Brisbane'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'Mount Everest lies on the border between Nepal and which country?',
      <String>['India', 'China (Tibet)', 'Bhutan', 'Pakistan'],
      1,
      'Geography',
    ),
    TriviaQuestion(
      'Which desert is the largest hot desert on Earth?',
      <String>['Gobi', 'Kalahari', 'Sahara', 'Mojave'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'Which ocean is the deepest on Earth?',
      <String>['Atlantic', 'Indian', 'Pacific', 'Arctic'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'In which country would you find the ancient city of Machu Picchu?',
      <String>['Mexico', 'Peru', 'Chile', 'Colombia'],
      1,
      'Geography',
    ),
    TriviaQuestion(
      'What is the capital city of Japan?',
      <String>['Kyoto', 'Osaka', 'Tokyo', 'Yokohama'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'Which continent has zero permanent human population?',
      <String>['Australia', 'Antarctica', 'South America', 'Europe'],
      1,
      'Geography',
    ),
    TriviaQuestion(
      'Which European city is famous for its network of canals and gondolas?',
      <String>['Milan', 'Venice', 'Florence', 'Naples'],
      1,
      'Geography',
    ),
    TriviaQuestion(
      'Which country is both in Europe and Asia across the Bosporus Strait?',
      <String>['Greece', 'Turkey', 'Romania', 'Bulgaria'],
      1,
      'Geography',
    ),
    TriviaQuestion(
      'What is the largest island in the world (not counting continents)?',
      <String>['Madagascar', 'Borneo', 'Greenland', 'New Guinea'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'Which South American country speaks Portuguese as its official language?',
      <String>['Argentina', 'Brazil', 'Colombia', 'Ecuador'],
      1,
      'Geography',
    ),
    TriviaQuestion(
      'The Great Barrier Reef lies off the coast of which country?',
      <String>['New Zealand', 'Fiji', 'Australia', 'Philippines'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'Which U.S. state is nicknamed the "Sunshine State"?',
      <String>['California', 'Arizona', 'Florida', 'Hawaii'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'What is the capital of Canada?',
      <String>['Toronto', 'Vancouver', 'Ottawa', 'Montreal'],
      2,
      'Geography',
    ),
    TriviaQuestion(
      'Which mountain range separates Europe from Asia?',
      <String>['Alps', 'Andes', 'Ural Mountains', 'Rockies'],
      2,
      'Geography',
    ),

    // Gaming & Tech (18)
    TriviaQuestion(
      'In standard Chess, which piece can leap over other pieces?',
      <String>['Bishop', 'Knight', 'Rook', 'Queen'],
      1,
      'Gaming',
    ),
    TriviaQuestion(
      'What color are the ghosts in Pac-Man named Blinky, Pinky, Inky, and Clyde — which one is orange?',
      <String>['Blinky', 'Pinky', 'Inky', 'Clyde'],
      3,
      'Gaming',
    ),
    TriviaQuestion(
      'In computing, how many bits make up 1 byte?',
      <String>['4', '8', '16', '32'],
      1,
      'Tech',
    ),
    TriviaQuestion(
      'Which classic block-stacking puzzle game was created by Alexey Pajitnov in 1984?',
      <String>['Breakout', 'Tetris', 'Columns', 'Sokoban'],
      1,
      'Gaming',
    ),
    TriviaQuestion(
      'What does "CPU" stand for in computer hardware?',
      <String>['Central Processing Unit', 'Core Power Utility', 'Computer Program User', 'Central Program Unit'],
      0,
      'Tech',
    ),
    TriviaQuestion(
      'In Minecraft, which material is needed to mine Obsidian?',
      <String>['Iron Pickaxe', 'Gold Pickaxe', 'Diamond Pickaxe', 'Stone Pickaxe'],
      2,
      'Gaming',
    ),
    TriviaQuestion(
      'What was the name of Mario\'s original debut arcade game in 1981 (as Jumpman)?',
      <String>['Mario Bros.', 'Donkey Kong', 'Pac-Man', 'Galaga'],
      1,
      'Gaming',
    ),
    TriviaQuestion(
      'In binary, what decimal number does 1010 represent?',
      <String>['8', '10', '12', '14'],
      1,
      'Tech',
    ),
    TriviaQuestion(
      'Which company created the Flutter UI toolkit?',
      <String>['Apple', 'Microsoft', 'Google', 'Meta'],
      2,
      'Tech',
    ),
    TriviaQuestion(
      'In a standard deck of 52 playing cards, how many cards belong to each suit?',
      <String>['10', '12', '13', '14'],
      2,
      'Gaming',
    ),
    TriviaQuestion(
      'What does "HTTP" stand for on the web?',
      <String>['HyperText Transfer Protocol', 'High Tech Text Process', 'Host Terminal Transfer Path', 'Hyperlink Transmission Tool'],
      0,
      'Tech',
    ),
    TriviaQuestion(
      'Which board game uses properties like Boardwalk and Park Place?',
      <String>['Clue', 'Risk', 'Monopoly', 'Scrabble'],
      2,
      'Gaming',
    ),
    TriviaQuestion(
      'In Zelda games, what is the name of the green-clad hero you play as?',
      <String>['Zelda', 'Link', 'Ganon', 'Epona'],
      1,
      'Gaming',
    ),
    TriviaQuestion(
      'How many squares are on a standard 8×8 chessboard?',
      <String>['48', '56', '64', '72'],
      2,
      'Gaming',
    ),
    TriviaQuestion(
      'Which programming language is named after a British comedy group?',
      <String>['Ruby', 'Python', 'Swift', 'Kotlin'],
      1,
      'Tech',
    ),
    TriviaQuestion(
      'In Connect Four, how many columns wide is the standard vertical grid?',
      <String>['6', '7', '8', '9'],
      1,
      'Gaming',
    ),
    TriviaQuestion(
      'What shortcut key combination commonly copies selected text on Windows?',
      <String>['Ctrl + X', 'Ctrl + C', 'Ctrl + V', 'Ctrl + Z'],
      1,
      'Tech',
    ),
    TriviaQuestion(
      'In Rocket League, players hit a giant ball using what?',
      <String>['Spaceships', 'Rocket-powered cars', 'Hoverboards', 'Robots'],
      1,
      'Gaming',
    ),

    // History & Culture (15)
    TriviaQuestion(
      'In which year did Apollo 11 first land humans on the Moon?',
      <String>['1965', '1969', '1972', '1975'],
      1,
      'History',
    ),
    TriviaQuestion(
      'Who painted the Mona Lisa?',
      <String>['Michelangelo', 'Raphael', 'Leonardo da Vinci', 'Donatello'],
      2,
      'Culture',
    ),
    TriviaQuestion(
      'Which ancient civilization built the pyramids of Giza?',
      <String>['Roman', 'Greek', 'Egyptian', 'Mayan'],
      2,
      'History',
    ),
    TriviaQuestion(
      'Who wrote the plays "Romeo and Juliet" and "Hamlet"?',
      <String>['Charles Dickens', 'William Shakespeare', 'Jane Austen', 'Mark Twain'],
      1,
      'Culture',
    ),
    TriviaQuestion(
      'Which ship sank on its maiden voyage in April 1912?',
      <String>['Lusitania', 'Britannic', 'Titanic', 'Olympic'],
      2,
      'History',
    ),
    TriviaQuestion(
      'What musical instrument has 88 keys on a standard modern model?',
      <String>['Harpsichord', 'Accordion', 'Piano', 'Pipe Organ'],
      2,
      'Culture',
    ),
    TriviaQuestion(
      'Which wonder of the ancient world was a towering lighthouse in Egypt?',
      <String>['Colossus of Rhodes', 'Lighthouse of Alexandria', 'Hanging Gardens', 'Temple of Artemis'],
      1,
      'History',
    ),
    TriviaQuestion(
      'Who invented the practical incandescent light bulb system and phonograph?',
      <String>['Nikola Tesla', 'Thomas Edison', 'Alexander Bell', 'James Watt'],
      1,
      'History',
    ),
    TriviaQuestion(
      'In Greek mythology, who is the god of the sea?',
      <String>['Zeus', 'Hades', 'Poseidon', 'Apollo'],
      2,
      'Culture',
    ),
    TriviaQuestion(
      'Which wall fell in November 1989, symbolizing the end of the Cold War?',
      <String>['Hadrian\'s Wall', 'Berlin Wall', 'Great Wall', 'Western Wall'],
      1,
      'History',
    ),
    TriviaQuestion(
      'What language was primarily spoken in the Roman Empire?',
      <String>['Greek', 'Latin', 'Etruscan', 'Phoenician'],
      1,
      'History',
    ),
    TriviaQuestion(
      'Which famous painter cut off part of his own ear and painted "The Starry Night"?',
      <String>['Claude Monet', 'Pablo Picasso', 'Vincent van Gogh', 'Salvador Dalí'],
      2,
      'Culture',
    ),
    TriviaQuestion(
      'How many rings appear on the Olympic flag?',
      <String>['4', '5', '6', '7'],
      1,
      'Culture',
    ),
    TriviaQuestion(
      'Which explorer\'s expedition completed the first circumnavigation of the Earth?',
      <String>['Marco Polo', 'Ferdinand Magellan', 'Vasco da Gama', 'James Cook'],
      1,
      'History',
    ),
    TriviaQuestion(
      'What traditional Japanese art involves folding paper into decorative shapes?',
      <String>['Bonsai', 'Origami', 'Calligraphy', 'Ikebana'],
      1,
      'Culture',
    ),

    // Nature & Animals (15)
    TriviaQuestion(
      'What is the fastest land animal in short bursts?',
      <String>['Pronghorn', 'Cheetah', 'Greyhound', 'Springbok'],
      1,
      'Nature',
    ),
    TriviaQuestion(
      'How many hearts does an octopus have?',
      <String>['1', '2', '3', '4'],
      2,
      'Nature',
    ),
    TriviaQuestion(
      'Which bird is capable of hovering and flying backwards?',
      <String>['Kingfisher', 'Hummingbird', 'Swift', 'Swallow'],
      1,
      'Nature',
    ),
    TriviaQuestion(
      'What is the largest mammal on Earth?',
      <String>['African Elephant', 'Blue Whale', 'Sperm Whale', 'Orca'],
      1,
      'Nature',
    ),
    TriviaQuestion(
      'Which mammal is capable of true sustained flight?',
      <String>['Flying Squirrel', 'Sugar Glider', 'Bat', 'Colugo'],
      2,
      'Nature',
    ),
    TriviaQuestion(
      'What do bees collect from flowers to make honey?',
      <String>['Pollen only', 'Nectar', 'Sap', 'Dew'],
      1,
      'Nature',
    ),
    TriviaQuestion(
      'Which animal has the longest neck of any living mammal?',
      <String>['Camel', 'Ostrich', 'Giraffe', 'Alpaca'],
      2,
      'Nature',
    ),
    TriviaQuestion(
      'What is a group of lions called?',
      <String>['Pack', 'Herd', 'Pride', 'Pod'],
      2,
      'Nature',
    ),
    TriviaQuestion(
      'Which plant grows fastest, up to nearly a meter in a single day?',
      <String>['Oak tree', 'Bamboo', 'Cactus', 'Sunflower'],
      1,
      'Nature',
    ),
    TriviaQuestion(
      'Which ocean creature is actually a mammal, not a fish?',
      <String>['Whale Shark', 'Dolphin', 'Manta Ray', 'Seahorse'],
      1,
      'Nature',
    ),
    TriviaQuestion(
      'What color is a polar bear\'s skin underneath its white fur?',
      <String>['Pink', 'White', 'Black', 'Gray'],
      2,
      'Nature',
    ),
    TriviaQuestion(
      'Which sense is a shark especially famous for detecting tiny electric fields with?',
      <String>['Electroreception', 'Echolocation', 'Infrared vision', 'Taste'],
      0,
      'Nature',
    ),
    TriviaQuestion(
      'How many legs does a spider have?',
      <String>['6', '8', '10', '12'],
      1,
      'Nature',
    ),
    TriviaQuestion(
      'Which tree produces acorns?',
      <String>['Maple', 'Pine', 'Oak', 'Birch'],
      2,
      'Nature',
    ),
    TriviaQuestion(
      'What process do green plants use to turn sunlight into sugar?',
      <String>['Fermentation', 'Photosynthesis', 'Respiration', 'Transpiration'],
      1,
      'Nature',
    ),
  ];
}
