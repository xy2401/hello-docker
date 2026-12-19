-- MariaDB 10.6+ 标准 FETCH FIRST ... WITH TIES：第 4 名存在同分并列时一并返回
SELECT player_id, nickname, score
FROM leaderboard
ORDER BY score DESC
OFFSET 0 ROWS FETCH FIRST 4 ROWS WITH TIES;
