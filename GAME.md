Your task is to implement a game prototype using Flutter and Flume. Use also sprites in this directory.

# The game description

It is a 2D game where the main hero fights agains monsters.

Camera is looks from the top to bottom with an angle. Approximately like in Diablo 2.

Camera follow the hero lie in diablo 2.

The main character can be controller with WASD buttons in 8 directions.

# Combat mechanics

The hero has two attack:
- Fast attack (keybind J)
- Strong attach (keybind K)

Each attack animation has 3 phases:
1. Back swing - part of animation when the hero swings the weapon back
2. forward swing - part of animation when the hero strikes with the weapon forward.
3. Hit - shot time when the weapon hits the enemy.
4. Return - hero returns in the original position like before the hit.

Hero can combine attacks if the player presses another attack during the hit animation time.
If it happens, the next attack animation happens faster.

If the player misses the animation window, the combo breaks and the attack animation time resets. If the player presses attack before the hit animation window, the combo drops. 

The player can combine infinite number of attacks each next combined attack will have shorten animation time and proportionally smaller hit window.

If the player misses and deal no damage, next attack does not become a part of the combo and the amination time resets back to normal.

If the player combines attacks but hit differnt targets, the combo continues as the player would hit the same target.

When the player presses a direction from WASD and fast attack, hero make a short dash attack. The hero moves in the pressed direction and turns in the same direction and quickly dashes in that direction. If player presses strong attack, the dash is significantly longer. These attacks can be combined as well.

Weapons:
There are 3 kinds on weapons. Player can switch between them using 1, 2, 3 buttons.
1. Sword - average range length, average speed, wide attack angle, every 3rd attack in combo make the hero rotate 360 degrees and attack all enemies around.
2. Hammer - average range, slow attacks, average attack angle, every 3rd attack in combo attacks the ground and stuns enemies for a short period of time.
3. Spear - long attack, average speed, narrow attack range, every 3rd attack in combo has longer range and pushes enemies back slightly.

If hero changes the weapon and attacks, this attack can be combed with previous attack.

# Demo

For the purpose of the demo you need to implement 2 rooms:
- Training room
- Battle room

There is a portal between these rooms.

In the training room, there are the hero and a dummy monster which has a lot of HP and these HP fully regenerates after 3 seconds without taking damage. The dummy monster does not move.

The main feature of the training room is the player can configure the combat mechanic there. The player can see parameters of each attack for each weapon like:

- Fast attack and strong attacks back swing, forward swing, hit, and return for each weapon.
- Directed fast attack and strong attack dash distace.
- Speed increase for each attack in a combo (e.g. 10% increase).

When the player changes any of these parameters, they are applied immediately.

In the battle room, monsters constantly spawning 1 monster every 5 seconds. Then these monsters attack the hero. Overtime monsters slowly become more and more stronger. This room is like 3x camera size.

There are 2 types of monsters:
- Melee. They need to get to the hero to attack.
- Range. They throw projectiles in half screen distance.

# Implementation

Feel free to create a new directory in this folder for the game project and use any sprites from this directory.

Make sure the game does not crash. Layout is correct. Combat mechanics are 100% responsive and if the user quickly presses several buttons mechanics work as they are supposed to work.

# Before start

This documentation may miss something important which makes you decide on your own. This is bad. If there are open questions. Ask them first before starting the implementation.


# FAQ
How should combo chaining transition from the Hit phase into the next attack, and how should pressing J/K too early (before Hit) behave??
- Too early J/K are ignored. When the player presses attack in the moment of the current attack hit, we combo the next attack by immediately increasing the attack speed and playing return, back swing, forward swing, and hit animations with increased speed.

Is aiming strictly 8-directional via WASD (no mouse aiming)?
- Yes

While an attack animation is playing, is normal WASD walking locked so the hero only moves via dash attacks (triggered whenever WASD is held at the moment J/K is pressed, including when queuing a combo during Hit)?
- Yes

Which phase(s) should the dash movement cover (e.g., across Back swing + Forward swing so the hero lands right as Hit starts)?
- Dash movement takes Back swing and forward swing time. Yes, hit starts after hero lands.

Beyond timing and dash distance, should Strong attacks deal ~2x damage (and slightly stronger knockback/stun)?
- Strong attack should be 1.5 times slower and dels 1.5 more damage. Also, it should have different animation.

Does the “every 3rd attack in a combo” special effect (360° spin for Sword, ground stun for Hammer, long-range pushback for Spear) trigger on every 3rd attack (#3, #6, #9…) regardless of whether J or K was pressed?
- Yes, no matter which weapon and which attack is pressed. #3, #6, etc. attack mush be in combo.

Should combo speed scale multiplicatively (baseDuration / (1 + rate)^comboCount) or linearly (baseDuration / (1 + rate * comboCount))?
- multiplicatively

If the player presses 1/2/3 during an ongoing swing (for example, right before or during Hit to combo into another weapon), should the current swing finish with the old weapon and switch to the new weapon as soon as the next attack’s Back swing begins?
- Yes, the swing completes with the current weapon and switches after the return animation. Switch is instant.

Besides phase durations (back swing, forward swing, hit, return), dash distances, and combo speed %, would you also like weapon damage, range, and attack angle exposed in the config panel, or keep it strictly to the fields listed in GAME.md?
- Yes, the much configuration is provided the better. Including monster attack, HP, ranges, etc. It is OK, if I can just edit a YAML file in the game which is applied after saving.

In the Battle Room, should the hero have HP and on death show a Game Over prompt (retry Battle Room / return to Training Room), and should stepping into the portal reset Battle Room monsters & restore HP?
- On death, return hero to the training room. Leaving the battle room resets monsters.

Which target platform will you run this on primarily (Linux desktop, Web, or both), using Flutter + Flame (flame package)?
- Let's target browser in the beginnig.
